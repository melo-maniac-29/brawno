import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:path_provider/path_provider.dart';
import 'package:timezone/timezone.dart' show TZDateTime, UTC;

/// The notification at the end of a rest. There is only ever one.
abstract class RestAlert {
  /// Sets or moves the alert.
  Future<void> schedule(int atMs, String body);

  /// Removes it, whether it is still waiting or already showing.
  Future<void> cancel();
}

class NotificationRestAlert implements RestAlert {
  static const _id = 1;

  final _plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _ready;

  AndroidFlutterLocalNotificationsPlugin get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()!;

  Future<void> _init() => _ready ??= _plugin.initialize(
    settings: const InitializationSettings(android: AndroidInitializationSettings('ic_launcher_monochrome')),
  );

  @override
  Future<void> schedule(int atMs, String body) async {
    await _init();
    // Asks the first time only; a refusal leaves the timer working inside the app.
    await _android.requestNotificationsPermission();
    final exact = await _exact();
    // The question above may have taken longer than the rest.
    if (atMs <= DateTime.now().millisecondsSinceEpoch) return;
    await _plugin.zonedSchedule(
      id: _id,
      title: 'Rest is over',
      body: body,
      scheduledDate: TZDateTime.fromMillisecondsSinceEpoch(UTC, atMs),
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'rest',
          'Rest timer',
          channelDescription: 'Tells you when a rest is over',
          importance: Importance.high,
          priority: Priority.high,
          category: AndroidNotificationCategory.alarm,
        ),
      ),
      androidScheduleMode: exact ? AndroidScheduleMode.exactAllowWhileIdle : AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }

  /// Whether the alert may ring on the second. Android shows a settings page to
  /// allow it, so that is asked once for the life of the app.
  Future<bool> _exact() async {
    if (await _android.canScheduleExactNotifications() ?? false) return true;
    final asked = File('${(await getApplicationSupportDirectory()).path}/asked_exact_alarms');
    if (await asked.exists()) return false;
    await asked.create();
    await _android.requestExactAlarmsPermission();
    return await _android.canScheduleExactNotifications() ?? false;
  }

  @override
  Future<void> cancel() async {
    await _init();
    await _plugin.cancel(id: _id);
  }
}
