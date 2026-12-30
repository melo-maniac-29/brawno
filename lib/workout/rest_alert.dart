import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' show TZDateTime, UTC;

/// The notification at the end of a rest. There is only ever one.
abstract class RestAlert {
  /// Whether the phone lets the app post it.
  Future<bool> allowed();

  /// Has Android ask the person, and says what they answered. Android only asks
  /// a couple of times; after that this is false at once.
  Future<bool> ask();

  /// Sets or moves the alert. It is not shown unless [allowed]. With [quiet] it rings and
  /// vibrates as ever, but Android does not drop its banner over what is in front.
  Future<void> schedule(int atMs, String body, {required String title, bool quiet = false});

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
  Future<bool> allowed() async {
    await _init();
    return await _android.areNotificationsEnabled() ?? false;
  }

  @override
  Future<bool> ask() async {
    await _init();
    return await _android.requestNotificationsPermission() ?? false;
  }

  @override
  Future<void> schedule(int atMs, String body, {required String title, bool quiet = false}) async {
    await _init();
    // Without this Android may ring some minutes late. Android 12 lets people turn it off.
    final exact = await _android.canScheduleExactNotifications() ?? false;
    final calm = quiet && await _asMade();
    // The rest may be over by now.
    if (atMs <= DateTime.now().millisecondsSinceEpoch) return;
    await _plugin.zonedSchedule(
      id: _id,
      title: title,
      body: body,
      scheduledDate: TZDateTime.fromMillisecondsSinceEpoch(UTC, atMs),
      // Android decides about the banner by the channel. The same id moves the one alert.
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          calm ? 'rest_open' : 'rest',
          calm ? 'Rest timer, app open' : 'Rest timer',
          channelDescription: calm
              ? 'The same while you look at your workout, without the banner'
              : 'Tells you when a rest is over',
          importance: calm ? Importance.defaultImportance : Importance.high,
          priority: calm ? Priority.defaultPriority : Priority.high,
          category: AndroidNotificationCategory.alarm,
        ),
      ),
      androidScheduleMode: exact ? AndroidScheduleMode.exactAllowWhileIdle : AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }

  /// Whether "Rest timer" is still as it was made. Someone who silenced it in Android's settings
  /// must not hear the other one instead.
  Future<bool> _asMade() async {
    final channels = await _android.getNotificationChannels() ?? const [];
    final rest = channels.where((c) => c.id == 'rest').firstOrNull;
    return rest == null || rest.importance == Importance.high && rest.playSound && rest.enableVibration;
  }

  @override
  Future<void> cancel() async {
    await _init();
    await _plugin.cancel(id: _id);
  }
}
