import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../core/lang.dart' show tr;
import '../core/settings.dart';

/// Phone notifications for urgent match events while HUNTED is not on screen. The match keeps running
/// in the background because of its location notice, so no push service is involved.
abstract final class Alerts {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static Future<void> prepare() async {
    if (_ready || !Settings.instance.alerts) return;
    try {
      await _plugin.initialize(settings: const InitializationSettings(android: AndroidInitializationSettings('ic_stat_hunted'), iOS: DarwinInitializationSettings()));
      await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
      _ready = true;
    } catch (e) {
      debugPrint('alerts: $e');
    }
  }

  static bool get _away => switch (WidgetsBinding.instance.lifecycleState) { AppLifecycleState.paused || AppLifecycleState.hidden || AppLifecycleState.inactive => true, _ => false };

  /// A newer alert replaces the older one: only the latest matters during a hunt.
  static Future<void> show(String text) async {
    if (!_ready || !_away || !Settings.instance.alerts) return;
    try {
      await _plugin.show(
          id: 1, title: 'HUNTED', body: tr(text),
          notificationDetails: NotificationDetails(
              android: AndroidNotificationDetails('match', tr('Match alerts'), importance: Importance.max, priority: Priority.high, category: AndroidNotificationCategory.event, visibility: NotificationVisibility.public),
              iOS: const DarwinNotificationDetails(interruptionLevel: InterruptionLevel.timeSensitive)));
    } catch (e) {
      debugPrint('alert: $e');
    }
  }

  static Future<void> clear() async {
    if (!_ready) return;
    try {
      await _plugin.cancel(id: 1);
    } catch (e) {
      debugPrint('alerts: $e');
    }
  }
}
