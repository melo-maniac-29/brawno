/// One alert on a day of the plan, made on the phone. Nothing is sent anywhere.
library;

import 'dart:async';

import 'package:fit_app/app.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/week/week.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/questions.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' show TZDateTime, UTC;

typedef TrainingAlert = ({int at, String title});

/// Puts these in place of every training-day alert the phone has waiting. Tests set it.
Future<void> Function(List<TrainingAlert>) setTrainingAlerts = _notify;

/// The next two planned days at most, so an app that is not opened goes quiet after two alerts.
Future<List<TrainingAlert>> trainingAlertsDue() async {
  if (settings.value.trainingAlert != true) return const [];
  final starts = [
    for (final w in await store.workouts(limit: 8))
      if (DateTime.fromMillisecondsSinceEpoch(w.startedMs) case final at) at.hour * 60 + at.minute,
  ]..sort();
  if (starts.isEmpty) return const [];
  // The plan times it by the last 8 workouts, and promises it from the third: until there are 8, by those there are.
  // shortcut: the middle time of day, so times on both sides of midnight average badly.
  final usual = starts[starts.length ~/ 2];
  final now = DateTime.fromMillisecondsSinceEpoch(live.now());
  final day = dayOf(live.now());
  final routines = await loadRoutines();
  final due = <TrainingAlert>[];
  for (final planned in [...await viewWeek(day), ...await viewWeek(DateTime(day.year, day.month, day.day + 7))]) {
    final routine = routines.byId[planned.routineId];
    if (routine == null || planned.doneWorkout != null || due.length == 2) continue;
    final date = DateTime.parse(planned.date);
    final at = DateTime(date.year, date.month, date.day, usual ~/ 60, usual % 60);
    if (!at.isAfter(now)) continue;
    final minutes = routineMinutes(routine, routines.exercises);
    due.add((at: at.millisecondsSinceEpoch, title: '${routine.name} today. About $minutes min.'));
  }
  return due;
}

Future<void>? _syncing;

/// One at a time, in the order asked.
Future<void> syncTrainingAlerts() {
  final before = _syncing;
  return _syncing = () async {
    if (before != null) await before;
    try {
      await setTrainingAlerts(await trainingAlertsDue());
    } on Object catch (e) {
      debugPrint('training days: no alert: $e');
    }
  }();
}

/// Keeps them right from now on: after a workout, a changed plan, and each time the app is opened.
void startTrainingAlerts() {
  dataChanged.addListener(() => unawaited(syncTrainingAlerts()));
  AppLifecycleListener(onResume: () => unawaited(syncTrainingAlerts()));
  unawaited(syncTrainingAlerts());
}

/// The person's answer. False where they want it and the phone does not allow it.
Future<bool> setTrainingAlert(bool on) async {
  final allowed = on && (await live.mayAlert() || await live.askToAlert());
  await changeSettings(settings.value.change(trainingAlert: allowed));
  await syncTrainingAlerts();
  return allowed || !on;
}

/// Asked once, on the Done page of the third workout, where there is a plan to tell of.
class TrainingAsk extends StatefulWidget {
  const TrainingAsk(this.workoutId, {super.key});
  final int workoutId;

  @override
  State<TrainingAsk> createState() => _TrainingAskState();
}

class _TrainingAskState extends State<TrainingAsk> {
  var _ask = false;

  @override
  void initState() {
    super.initState();
    _look();
  }

  Future<void> _look() async {
    if (settings.value.trainingAlert != null) return;
    try {
      if (await askAfter(widget.workoutId) != Ask.trainingDays) return;
      if ((await viewWeek(today())).every((d) => d.routineId == null)) return;
      if (mounted) setState(() => _ask = true);
    } on Object catch (e) {
      // Settings has the switch.
      debugPrint('training days: not asked: $e');
    }
  }

  Future<void> _answer(bool on) async {
    setState(() => _ask = false);
    final messenger = ScaffoldMessenger.of(context);
    var allowed = true;
    if (!await attempt(context, () async => allowed = await setTrainingAlert(on))) return;
    if (!allowed) showNote(messenger, "Allow notifications for Brawno in the phone's settings first.");
  }

  @override
  Widget build(BuildContext context) => !_ask
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Shall the phone tell you on training days?', style: AppType.say),
              const SizedBox(height: 4),
              Text(
                'One message on the days of your plan, at the time you usually go. Nothing on rest days.',
                style: AppType.text,
              ),
              Wrap(
                spacing: 32,
                children: [QuietAction('Yes, tell me', () => _answer(true)), QuietAction('No', () => _answer(false))],
              ),
            ],
          ),
        );
}

final _plugin = FlutterLocalNotificationsPlugin();

/// Never that of the rest timer or of a planned workout.
const _firstId = 0x40000001;

Future<void> _notify(List<TrainingAlert> alerts) async {
  await _plugin.initialize(
    settings: const InitializationSettings(android: AndroidInitializationSettings('ic_launcher_monochrome')),
  );
  for (final waiting in await _plugin.pendingNotificationRequests()) {
    if (waiting.payload == 'training') await _plugin.cancel(id: waiting.id);
  }
  for (final (i, alert) in alerts.indexed) {
    await _plugin.zonedSchedule(
      id: _firstId + i,
      title: alert.title,
      payload: 'training',
      scheduledDate: TZDateTime.fromMillisecondsSinceEpoch(UTC, alert.at),
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'training',
          'Training days',
          channelDescription: 'One message on the days of your plan',
          category: AndroidNotificationCategory.reminder,
        ),
      ),
      // A minute is not promised.
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }
}
