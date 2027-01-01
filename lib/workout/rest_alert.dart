import 'dart:isolate';
import 'dart:ui';

import 'package:fit_app/app.dart';
import 'package:fit_app/library/how.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/frb_generated.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:path_provider/path_provider.dart';
import 'package:timezone/timezone.dart' show TZDateTime, UTC;

/// The two buttons of the clock on the lock screen: more rest, or none. Anything else, and a
/// button pressed when no rest runs, changes nothing.
Future<void> restAction(String? id, LiveModel model) async {
  if (model.workout?.rest == null) return;
  if (id == 'more') await model.changeRest(30);
  if (id == 'skip') await model.skipRest();
}

/// The name under which the open app hears that a button of the clock was pressed.
const _port = 'brawno.rest';

/// Has the open app read the workout again after a button of the clock changed it.
void onRestAction(void Function() changed) {
  final port = ReceivePort()..listen((_) => changed());
  IsolateNameServer.removePortNameMapping(_port);
  IsolateNameServer.registerPortWithName(port.sendPort, _port);
}

Future<void>? _started;

/// What the buttons need where no page of the app runs: the data file, the settings and the names.
Future<void> _start() async {
  DartPluginRegistrant.ensureInitialized();
  await RustLib.init();
  await store.openStoreIfClosed(path: '${(await getApplicationSupportDirectory()).path}/brawno.db');
  useHowTexts(await rootBundle.loadString('assets/how.json'));
}

/// Android runs this for a button of the clock, apart from the pages, also when the app was closed.
/// The core changes the rest as it does for the buttons of the rest page.
@pragma('vm:entry-point')
Future<void> restActionPressed(NotificationResponse response) async {
  await (_started ??= _start());
  await reloadSettings();
  final model = LiveModel(keepScreenOn: (_) async {});
  await model.load();
  await restAction(response.actionId, model);
  await model.alertsSet();
  IsolateNameServer.lookupPortByName(_port)?.send(null);
}

/// The notification at the end of a rest. There is only ever one.
abstract class RestAlert {
  /// Whether the phone lets the app post it.
  Future<bool> allowed();

  /// Has Android ask the person, and says what they answered. Android only asks
  /// a couple of times; after that this is false at once.
  Future<bool> ask();

  /// Sets or moves the alert. It is not shown unless [allowed]. With [quiet] it rings and
  /// vibrates as ever, but Android does not drop its banner over what is in front. With [clock]
  /// the time left is counted on the lock screen until then, beside those words.
  Future<void> schedule(int atMs, String body, {required String title, bool quiet = false, String? clock});

  /// Removes it, whether it is still waiting or already showing.
  Future<void> cancel();
}

class NotificationRestAlert implements RestAlert {
  static const _id = 1, _clockId = 2;

  final _plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _ready;

  AndroidFlutterLocalNotificationsPlugin get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()!;

  Future<void> _init() => _ready ??= _plugin.initialize(
    settings: const InitializationSettings(android: AndroidInitializationSettings('ic_launcher_monochrome')),
    onDidReceiveBackgroundNotificationResponse: restActionPressed,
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
  Future<void> schedule(int atMs, String body, {required String title, bool quiet = false, String? clock}) async {
    await _init();
    // Without this Android may ring some minutes late. Android 12 lets people turn it off.
    final exact = await _android.canScheduleExactNotifications() ?? false;
    final calm = quiet && await _asMade();
    // The rest may be over by now.
    final left = atMs - DateTime.now().millisecondsSinceEpoch;
    if (left <= 0) return;
    if (clock == null) {
      await _plugin.cancel(id: _clockId);
    } else {
      await _plugin.show(
        id: _clockId,
        title: 'Rest',
        body: clock,
        // Android counts the time down itself and takes the clock away at the end: nothing of
        // the app runs meanwhile, so it is right when the app was closed by the phone.
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'rest_clock',
            'Rest timer, while it runs',
            channelDescription: 'The time left, on the lock screen too',
            playSound: false,
            enableVibration: false,
            onlyAlertOnce: true,
            ongoing: true,
            autoCancel: false,
            when: atMs,
            usesChronometer: true,
            chronometerCountDown: true,
            timeoutAfter: left,
            visibility: NotificationVisibility.public,
            category: AndroidNotificationCategory.stopwatch,
            actions: const [
              AndroidNotificationAction('more', '+30 seconds', cancelNotification: false),
              AndroidNotificationAction('skip', 'Skip', cancelNotification: false),
            ],
          ),
        ),
      );
    }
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
    await _plugin.cancel(id: _clockId);
  }
}
