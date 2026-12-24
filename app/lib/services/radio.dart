import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:permission_handler/permission_handler.dart';

import 'api.dart';
import 'feedback.dart';

enum RadioLink { off, connecting, on, unavailable }

/// Push-to-talk voice over LiveKit. The server only issues a token for the player's own team room.
class RadioService extends ChangeNotifier {
  RadioService(this.match);
  final String match;
  RadioLink link = RadioLink.off;
  String? error;
  bool talking = false, deafened = false;
  List<String> speakers = [];
  lk.Room? _room;
  lk.EventsListener<lk.RoomEvent>? _events;
  Timer? _retry;
  int _tries = 0;
  bool _wanted = false, _held = false, _gone = false;
  DateTime _notBefore = DateTime(0);

  /// Called on every match update, so it must be cheap: it respects the waiting time after a failure.
  Future<void> connect() async {
    _wanted = true;
    if (_gone || link == RadioLink.on || link == RadioLink.connecting || DateTime.now().isBefore(_notBefore)) return;
    _set(RadioLink.connecting);
    try {
      final t = await Api.function('radio', {'match': match, 'action': 'token'});
      // 12 kbps Opus is genuinely narrow-band: voices arrive muffled, like a handset, and it saves battery.
      final room = lk.Room(
          roomOptions: const lk.RoomOptions(
              defaultAudioPublishOptions: lk.AudioPublishOptions(encoding: lk.AudioEncoding.presetTelephone),
              defaultAudioCaptureOptions: lk.AudioCaptureOptions(noiseSuppression: true, echoCancellation: true, autoGainControl: true)));
      _room = room;
      _events = room.createListener()
        ..on<lk.TrackUnmutedEvent>((_) => _refresh())
        ..on<lk.TrackMutedEvent>((_) => _refresh())
        ..on<lk.TrackSubscribedEvent>((_) => _refresh())
        ..on<lk.ParticipantDisconnectedEvent>((_) => _refresh())
        ..on<lk.RoomReconnectingEvent>((_) => _set(RadioLink.connecting))
        ..on<lk.RoomReconnectedEvent>((_) => _set(RadioLink.on))
        ..on<lk.RoomDisconnectedEvent>((_) => _lost());
      await room.connect(t['url'] as String, t['token'] as String);
      if (!_wanted) return await _close();
      _tries = 0;
      error = null;
      _set(RadioLink.on);
      _refresh();
    } on GameError catch (e) {
      error = '$e';
      if (e.code == 'RADIO_NOT_CONFIGURED' || e.code == 'NO_RADIO') {
        _notBefore = DateTime.now().add(const Duration(minutes: 1));
        _set(RadioLink.unavailable);
      } else {
        _lost();
      }
    } catch (e) {
      debugPrint('radio: $e');
      _lost();
    }
  }

  void _lost() {
    unawaited(_close());
    talking = false;
    speakers = [];
    Cue.radioStatic(false);
    _set(RadioLink.off);
    if (!_wanted) return;
    final wait = Duration(seconds: [2, 4, 8, 15][_tries.clamp(0, 3)]);
    _notBefore = DateTime.now().add(wait);
    _retry?.cancel();
    _retry = Timer(wait + const Duration(milliseconds: 50), connect);
    _tries++;
  }

  void _refresh() {
    final now = <String>[];
    for (final p in _room?.remoteParticipants.values ?? const <lk.RemoteParticipant>[]) {
      for (final pub in p.audioTrackPublications) {
        if (!pub.muted && pub.subscribed) now.add(p.name);
        if (deafened) {
          unawaited(pub.disable());
        } else {
          unawaited(pub.enable());
        }
      }
    }
    final before = speakers.isNotEmpty;
    speakers = deafened ? [] : now;
    if (speakers.isNotEmpty != before) {
      if (speakers.isNotEmpty) Cue.play('beep');
      Cue.radioStatic(speakers.isNotEmpty);
    }
    if (!_gone) notifyListeners();
  }

  /// Returns true if the server wants the player to confirm because of a disruption.
  Future<bool> press({bool confirmed = false}) async {
    if (link != RadioLink.on || talking) return false;
    _held = true;
    if (!(await Permission.microphone.request()).isGranted) {
      error = 'Allow the microphone to talk.';
      if (!_gone) notifyListeners();
      return false;
    }
    final r = await Api.map('radio_transmit', {'m': match, 'confirmed': confirmed});
    if (r['disrupted'] == true) return true;
    if (!_held || _room == null) return false; // Released while waiting: the microphone never opens.
    talking = true;
    notifyListeners();
    unawaited(Cue.play('beep'));
    unawaited(Cue.buzz([0, 30]));
    await _room?.localParticipant?.setMicrophoneEnabled(true);
    if (!_held) await _room?.localParticipant?.setMicrophoneEnabled(false);
    return false;
  }

  Future<void> release() async {
    _held = false;
    if (!talking) return;
    talking = false;
    if (!_gone) notifyListeners();
    unawaited(Cue.play('beep_end'));
    await _room?.localParticipant?.setMicrophoneEnabled(false);
  }

  void toggleDeafen() {
    deafened = !deafened;
    _refresh();
  }

  void _set(RadioLink l) {
    link = l;
    if (!_gone) notifyListeners();
  }

  Future<void> _close() async {
    final r = _room, e = _events;
    _room = null;
    _events = null;
    await e?.dispose();
    await r?.disconnect();
    await r?.dispose();
  }

  Future<void> disconnect() async {
    _wanted = _held = talking = false;
    _notBefore = DateTime(0);
    _retry?.cancel();
    speakers = [];
    unawaited(Cue.radioStatic(false));
    _set(RadioLink.off);
    await _close();
  }

  @override
  void dispose() {
    _gone = true;
    unawaited(disconnect());
    super.dispose();
  }
}
