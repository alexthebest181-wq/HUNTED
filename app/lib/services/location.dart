import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../core/lang.dart';
import '../core/settings.dart';

enum GpsProblem { off, denied, blocked }

/// Adaptive GPS: frequent while walking, sparse while still or in battery-saving mode.
class LocationService extends ChangeNotifier {
  Position? last;
  GpsProblem? problem;
  bool moving = true;
  StreamSubscription<Position>? _sub;
  Position? _rest;
  DateTime _movedAt = DateTime.now();
  bool _background = false, _gone = false;

  static Future<GpsProblem?> check({bool ask = true}) async {
    if (!await Geolocator.isLocationServiceEnabled()) return GpsProblem.off;
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied && ask) p = await Geolocator.requestPermission();
    return switch (p) {
      LocationPermission.denied => GpsProblem.denied,
      LocationPermission.deniedForever => GpsProblem.blocked,
      _ => null,
    };
  }

  Future<void> start({bool background = false, bool ask = true}) async {
    _background = background;
    final p = await check(ask: ask);
    if (_gone) return; // The match ended while the phone was asking for permission.
    problem = p;
    notifyListeners();
    if (problem == null) _listen();
  }

  void _listen() {
    _sub?.cancel();
    final slow = !moving || Settings.instance.batterySaver;
    // Tagging needs good fixes, so accuracy stays high; the saving comes from asking less often.
    final LocationSettings s = Platform.isIOS
        ? AppleSettings(
            accuracy: slow ? LocationAccuracy.high : LocationAccuracy.best, activityType: ActivityType.fitness,
            pauseLocationUpdatesAutomatically: false, allowBackgroundLocationUpdates: _background, showBackgroundLocationIndicator: _background)
        : AndroidSettings(
            accuracy: LocationAccuracy.best, intervalDuration: Duration(seconds: slow ? 4 : 1),
            foregroundNotificationConfig: _background
                ? ForegroundNotificationConfig(
                    notificationTitle: tr('HUNTED match running'), notificationText: tr('Your location is used until the match ends.'),
                    setOngoing: true, enableWakeLock: true)
                : null);
    _sub = Geolocator.getPositionStream(locationSettings: s).listen(_onFix, onError: (Object e) async {
      final p = await check(ask: false) ?? GpsProblem.off;
      if (_gone) return;
      problem = p;
      notifyListeners();
    });
  }

  void _onFix(Position p) {
    last = p;
    problem = null;
    final r = _rest ??= p;
    if (Geolocator.distanceBetween(r.latitude, r.longitude, p.latitude, p.longitude) > (p.accuracy * .7).clamp(5, 20)) {
      _rest = p;
      _movedAt = DateTime.now();
    }
    final now = DateTime.now().difference(_movedAt).inSeconds < 25;
    if (now != moving) {
      moving = now;
      _listen();
    }
    notifyListeners();
  }

  void retune() {
    if (_sub != null) _listen();
  }

  /// Ends tracking as soon as the match does.
  void stop() {
    _gone = true;
    _sub?.cancel();
    _sub = null;
  }

  @override
  void dispose() {
    _gone = true;
    _sub?.cancel();
    super.dispose();
  }
}
