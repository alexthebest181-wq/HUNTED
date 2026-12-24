import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:vibration/vibration.dart';

import '../core/settings.dart';

/// Sound effects and vibration.
abstract final class Cue {
  static final _players = <String, AudioPlayer>{};

  static Future<AudioPlayer> _player(String name) async {
    final old = _players[name];
    if (old != null) return old;
    final p = _players[name] = AudioPlayer(playerId: 'sfx_$name');
    await p.setAudioContext(AudioContextConfig(focus: AudioContextConfigFocus.mixWithOthers).build());
    return p;
  }

  static Future<void> play(String name) async {
    final v = Settings.instance.effects;
    if (v <= 0) return;
    try {
      final p = await _player(name);
      await p.stop();
      await p.play(AssetSource('audio/$name.wav'), volume: v);
    } catch (e) {
      debugPrint('sound $name: $e');
    }
  }

  static Future<void> radioStatic(bool on) async {
    try {
      if (!on) return await _players['static']?.stop();
      if (!Settings.instance.radioStatic || Settings.instance.effects <= 0) return;
      final p = await _player('static');
      await p.setReleaseMode(ReleaseMode.loop);
      await p.play(AssetSource('audio/static.wav'), volume: .18 * Settings.instance.effects);
    } catch (e) {
      debugPrint('static: $e');
    }
  }

  static Future<bool>? _vibrator;

  static Future<void> buzz([List<int> pattern = const [0, 60]]) async {
    if (!Settings.instance.vibration) return;
    try {
      if (await (_vibrator ??= Vibration.hasVibrator())) await Vibration.vibrate(pattern: pattern);
    } catch (e) {
      debugPrint('vibrate: $e');
    }
  }
}
