/// The alerts an hour before a planned workout, from this phone and on a channel of their own. Android
/// keeps them over a restart.
library;

import 'package:fit_app/meet/meet.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' show TZDateTime, UTC;

/// Marks ours among what the phone has waiting.
const _ours = 'meet';

class NotificationMeetAlerts implements MeetAlerts {
  final _plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _ready;

  Future<void> _init() => _ready ??= _plugin.initialize(
    settings: const InitializationSettings(android: AndroidInitializationSettings('ic_launcher_monochrome')),
  );

  AndroidFlutterLocalNotificationsPlugin get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()!;

  @override
  Future<void> ask() async {
    await _init();
    await _android.requestNotificationsPermission();
  }

  @override
  Future<void> clear() async {
    await _init();
    for (final shown in await _android.getActiveNotifications()) {
      if (shown.channelId == 'meet' && shown.id != null) await _plugin.cancel(id: shown.id!, tag: shown.tag);
    }
  }

  @override
  Future<void> set(List<MeetAlert> alerts) async {
    await _init();
    final wanted = {for (final a in alerts) a.id};
    for (final waiting in await _plugin.pendingNotificationRequests()) {
      if (waiting.payload == _ours && !wanted.contains(waiting.id)) await _plugin.cancel(id: waiting.id);
    }
    if (alerts.isEmpty) return;
    final exact = await _android.canScheduleExactNotifications() ?? false;
    for (final alert in alerts) {
      // The hour may have come while the others were set.
      if (alert.at <= DateTime.now().millisecondsSinceEpoch) continue;
      // The same id moves the one alert, so there are never two.
      await _plugin.zonedSchedule(
        id: alert.id,
        title: alert.title,
        body: alert.body,
        payload: _ours,
        scheduledDate: TZDateTime.fromMillisecondsSinceEpoch(UTC, alert.at),
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'meet',
            'Workouts together',
            channelDescription: 'Tells you an hour before a workout with others',
            importance: Importance.high,
            priority: Priority.high,
            category: AndroidNotificationCategory.reminder,
          ),
        ),
        androidScheduleMode: exact
            ? AndroidScheduleMode.exactAllowWhileIdle
            : AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }
}
