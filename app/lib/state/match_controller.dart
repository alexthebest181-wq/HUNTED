import 'dart:async';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show RealtimeChannel;
import 'package:wakelock_plus/wakelock_plus.dart';

import '../core/settings.dart';
import '../map/game_map.dart';
import '../services/alerts.dart';
import '../services/api.dart';
import '../services/feedback.dart';
import '../services/location.dart';
import '../services/proximity.dart';
import '../services/radio.dart';

class Notice {
  Notice(this.text, {this.urgent = false});
  final String text;
  final bool urgent;
}

/// Sends position, receives this player's filtered view of the match, and turns events into cues.
/// It never decides an outcome.
class MatchController extends ChangeNotifier with WidgetsBindingObserver {
  MatchController(this.id) : radio = RadioService(id);
  final String id;
  final gps = LocationService();
  final RadioService radio;
  final _ble = ProximityService();
  final _battery = Battery();
  Json? s;
  bool offline = false, tagging = false, missing = false;

  /// Why the match could not be opened at all, if it could not.
  String? failed;
  Notice? notice;
  List<Spot> route = [];
  RealtimeChannel? _channel;
  Timer? _beat, _second, _hide, _batteryTimer, _pulse;
  Duration _skew = Duration.zero;
  int _lastEvent = -1, _warnedBattery = 100, _tick = 0;
  bool _sending = false, _again = false, _gone = false;

  String get phase => s?['phase'] as String? ?? 'prep';
  bool get survivor => s?['team'] == 'survivor';
  bool get alive => s?['status'] == 'alive';
  bool get over => phase == 'ended';
  DateTime get now => DateTime.now().toUtc().add(_skew);
  List<Json> list(String k) => [for (final e in (s?[k] as List?) ?? const []) Map<String, dynamic>.from(e as Map)];
  int left(Object? iso) => iso == null ? 0 : (DateTime.parse('$iso').difference(now).inMilliseconds / 1000).ceil().clamp(0, 99999);
  int get timeLeft => left(s?[phase == 'prep' ? 'hunt_at' : 'ends_at']);

  Future<void> start() async {
    WidgetsBinding.instance.addObserver(this);
    Settings.instance.addListener(gps.retune);
    unawaited(_awake(true));
    _channel = Api.watch('match_pulse', 'match_id', id, _onPulse);
    _second = Timer.periodic(const Duration(seconds: 1), (_) => _everySecond());
    _batteryTimer = Timer.periodic(const Duration(minutes: 1), (_) => _checkBattery());
    gps.addListener(_changed);
    radio.addListener(_changed);
    unawaited(beat()); // A slow connection must not delay the first GPS fix.
    await gps.start(background: true);
    if (_gone) return;
    unawaited(Alerts.prepare());
    unawaited(_checkBattery());
  }

  Future<void> _awake(bool on) async {
    try {
      await WakelockPlus.toggle(enable: on);
    } catch (e) {
      debugPrint('wakelock: $e');
    }
  }

  void _schedule() {
    _beat?.cancel();
    if (_gone || over) return;
    // Survivors who are out only need to learn when the match ends.
    var wait = alive ? (s?[gps.moving ? 'send_moving' : 'send_still'] as num?)?.toDouble() ?? 3 : 8.0;
    if (alive && Settings.instance.batterySaver) wait = wait < 4 ? 4 : 6;
    // Keep objective and extraction timing smooth.
    if (s?['session'] != null || (s?['extraction'] as Map?)?['holding'] == true) wait = 2;
    _beat = Timer(Duration(milliseconds: (wait * 1000).round()), beat);
  }

  void _onPulse() {
    // Join bursts of changes into one request. A change after the request went out starts the next one.
    if (_pulse?.isActive ?? false) return;
    _pulse = Timer(const Duration(milliseconds: 200), beat);
  }

  Future<void> beat() async {
    if (_gone) return;
    if (_sending) {
      _again = true;
      return;
    }
    _sending = true;
    try {
      final p = gps.last;
      final sent = DateTime.now().toUtc();
      final r = await Api.map('heartbeat', {
        'm': id,
        if (p != null) ...{
          'at_lat': p.latitude, 'at_lng': p.longitude, 'accuracy': p.accuracy, 'mocked': p.isMocked,
          'age_ms': sent.difference(p.timestamp.toUtc()).inMilliseconds.clamp(0, 600000),
        },
      }, 10); // The next position replaces a stuck one.
      if (_gone) return;
      final got = DateTime.now().toUtc();
      _skew = DateTime.parse(r['now'] as String).difference(sent.add(got.difference(sent) ~/ 2));
      offline = false;
      failed = null;
      _apply(r);
    } on GameError catch (e) {
      if (e.code == 'OFFLINE') offline = true;
      if (e.code == 'NO_MATCH') missing = true;
      failed = '$e';
    } finally {
      _sending = false;
      _changed();
      if (_again) {
        _again = false;
        unawaited(beat());
      } else {
        _schedule();
      }
    }
  }

  void _apply(Json r) {
    final before = s;
    s = r;
    if (before != null && before['phase'] == 'prep' && r['phase'] == 'hunt') {
      Cue.play('hunt');
      Cue.buzz([0, 400, 150, 400]);
    }
    if (before?['status'] == 'alive' && r['status'] != 'alive') {
      final hunted = r['status'] == 'eliminated';
      Cue.play(hunted ? 'hunted' : 'extract');
      Cue.buzz(hunted ? [0, 700] : [0, 80, 80, 80]);
      Alerts.show(hunted ? 'YOU HAVE BEEN HUNTED' : r['status'] == 'escaped' ? 'YOU ESCAPED' : 'YOU WERE AWAY TOO LONG');
    }
    if (r['outside_left'] != null && before?['outside_left'] == null) {
      Cue.buzz([0, 500, 200, 500]);
      Alerts.show('RETURN TO THE PLAYING AREA!');
    }
    final near = (r['proximity'] as num?)?.toInt() ?? 0;
    if (near >= 2 && near > ((before?['proximity'] as num?)?.toInt() ?? 0)) Alerts.show(near == 3 ? 'DANGER' : 'Danger is close');
    final live = r['phase'] == 'hunt' && alive;
    if (live) {
      unawaited(radio.connect());
      if (r['ble_token'] != null) unawaited(_ble.advertise(r['ble_token'] as String));
    } else if (radio.link != RadioLink.off || !alive || over) {
      unawaited(radio.disconnect());
      unawaited(_ble.stop());
    }
    final first = _lastEvent < 0;
    for (final e in list('events')) {
      final n = e['id'] as int;
      // On the first load, old events are history, not news.
      if (!first && n > _lastEvent) _onEvent(e['kind'] as String, Map<String, dynamic>.from(e['data'] as Map));
      if (n > _lastEvent) _lastEvent = n;
    }
    if (_lastEvent < 0) _lastEvent = 0;
    if (over || !alive) gps.stop();
  }

  void _onEvent(String kind, Json d) {
    switch (kind) {
      case 'hunt_started': say('THE HUNT HAS BEGUN', urgent: true);
      case 'disconnected': say('PLAYER DISCONNECTED');
      case 'player_outside': say('${d['name']} is outside the playing area');
      case 'objective_done': say(d['hard'] == true ? 'Hard objective completed' : 'Objective completed'); Cue.play('done');
      case 'extraction_active': say(survivor ? 'EXTRACTION IS OPEN. Reach the marked zone.' : 'EXTRACTION IS ACTIVE', urgent: true); Cue.play('extract'); Cue.buzz([0, 200, 100, 200]);
      case 'sabotaged': say('An objective was sabotaged', urgent: true); Cue.play('alert'); Cue.buzz();
      case 'sabotage_done': say('Sabotage active for 30 seconds');
      case 'repaired': say('Sabotage cleared'); Cue.play('done');
      case 'relocated': say('An objective has moved');
      case 'radio_restored': say('Radio restored');
      case 'radio_ping': say('Transmission detected. Rough area marked.'); Cue.play('alert');
      case 'emergency': say('${d['name']}: ${d['text']}', urgent: true); Cue.play('beep'); Cue.buzz();
      case 'last_chance': say('LAST CHANCE SAVED YOU. Move!', urgent: true); Cue.play('alert'); Cue.buzz([0, 300, 100, 300]);
      case 'tag_blocked': say('The Survivor used Last Chance');
      case 'clue_found': say('Clue box opened. Check the map.'); Cue.play('done');
      case 'someone_eliminated': say('A Survivor has been hunted'); unawaited(Api.function('radio', {'match': id, 'action': 'sync'}).catchError((Object _) => <String, dynamic>{}));
      case 'escaped': say('${d['name']} escaped');
    }
  }

  void say(String t, {bool urgent = false}) {
    notice = Notice(t, urgent: urgent);
    if (urgent) Alerts.show(t);
    _hide?.cancel();
    _hide = Timer(Duration(seconds: urgent ? 6 : 4), () {
      notice = null;
      _changed();
    });
    _changed();
  }

  void _everySecond() {
    if (over || !alive) return _changed();
    _tick++;
    // Coarse on purpose: level only, never direction or distance.
    final level = (s?['proximity'] as num?)?.toInt() ?? 0;
    if (level == 3 || (level == 2 && _tick % 3 == 0) || (level == 1 && _tick % 6 == 0)) Cue.buzz(level == 3 ? [0, 120, 80, 120] : [0, 120]);
    if (s?['outside_left'] != null && _tick % 3 == 0) Cue.buzz([0, 300]);
    _changed();
  }

  Future<void> _checkBattery() async {
    try {
      final b = await _battery.batteryLevel;
      for (final mark in [10, 20]) {
        if (b <= mark && _warnedBattery > mark) {
          _warnedBattery = mark;
          say('Battery at $b%');
          break;
        }
      }
    } catch (e) {
      debugPrint('battery: $e');
    }
  }

  /// Runs a server action, shows any refusal, and refreshes.
  Future<T?> act<T>(Future<T> Function() f) async {
    try {
      final r = await f();
      unawaited(beat());
      return r;
    } on GameError catch (e) {
      say('$e');
      Cue.play('fail');
      return null;
    }
  }

  Future<void> tag() async {
    if (tagging) return;
    tagging = true;
    _changed();
    final seen = await _ble.scan();
    final r = await act(() => Api.map('tag', {'m': id, 'seen': seen}));
    tagging = false;
    if (r?['ok'] == true) {
      say('${r!['name']} HAS BEEN HUNTED', urgent: true);
      Cue.play('done');
      Cue.buzz([0, 200, 80, 200]);
    } else if (r != null) {
      say('${GameError('${r['reason']}')}');
      Cue.play('fail');
    }
    _changed();
  }

  void _changed() {
    if (!_gone) notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(beat());
      // Back from the phone's settings: location may be on now.
      if (gps.problem != null) unawaited(gps.start(background: true, ask: false));
    }
    if (state != AppLifecycleState.resumed) unawaited(radio.release()); // Never keep talking from a pocket.
  }

  @override
  void dispose() {
    _gone = true;
    WidgetsBinding.instance.removeObserver(this);
    Settings.instance.removeListener(gps.retune);
    for (final t in [_beat, _second, _hide, _batteryTimer, _pulse]) {
      t?.cancel();
    }
    final c = _channel;
    if (c != null) unawaited(Api.db.removeChannel(c));
    unawaited(_ble.stop());
    unawaited(Alerts.clear());
    unawaited(_awake(false));
    gps.dispose();
    radio.dispose();
    super.dispose();
  }
}
