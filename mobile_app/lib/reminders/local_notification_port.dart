import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'reminder_scheduler.dart';

/// Android local notifications (work offline). Alerts are scheduled as absolute instants (UTC), so
/// the phone's time zone setting does not matter. Needs the manifest/gradle changes listed in
/// docs/MOBILE_SETUP.md. NOT verified on a device yet.
class LocalNotificationPort implements NotificationPort {
  LocalNotificationPort._();
  static final LocalNotificationPort instance = LocalNotificationPort._();

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  Future<void> init() async {
    if (_ready) return;
    tzdata.initializeTimeZones();
    await _plugin.initialize(
      const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
    );
    final AndroidFlutterLocalNotificationsPlugin? android =
        _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    await android?.requestNotificationsPermission();
    await android?.requestExactAlarmsPermission();
    _ready = true;
  }

  static const NotificationDetails _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'reminders',
      'Reminders',
      channelDescription: 'Medicine, meals, appointments and events',
      importance: Importance.high,
      priority: Priority.high,
    ),
  );

  @override
  Future<void> cancelAll() async {
    await init();
    await _plugin.cancelAll();
  }

  @override
  Future<void> schedule(ScheduledAlert a) async {
    await init();
    final tz.TZDateTime when = tz.TZDateTime.from(a.at.toUtc(), tz.UTC);
    try {
      await _plugin.zonedSchedule(
        a.notificationId,
        a.title,
        a.body,
        when,
        _details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
      );
    } catch (e) {
      // Exact alarms may be refused by the user: fall back to an approximate time.
      debugPrint('Exact alarm refused, using inexact: $e');
      await _plugin.zonedSchedule(
        a.notificationId,
        a.title,
        a.body,
        when,
        _details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
      );
    }
  }
}
