/// The calendar week as the app shows it, and the routines its days point at.
library;

import 'package:fit_app/library/wording.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show Int64List;

/// The local day it is now.
DateTime today() => dayOf(live.now());

/// "2026-12-28", as the core knows a date.
String dateText(DateTime day) => '${day.year}-${'${day.month}'.padLeft(2, '0')}-${'${day.day}'.padLeft(2, '0')}';

/// [day] and the days after it. Built from the calendar, so a clock change does not shift one.
List<DateTime> daysFrom(DateTime day, int count) => [
  for (var i = 0; i < count; i++) DateTime(day.year, day.month, day.day + i),
];

/// What the week of [day] holds, Monday first.
Future<List<DayPlan>> viewWeek(DateTime day) {
  final days = daysFrom(weekStart(day), 8);
  return store.weekView(
    dayStartsMs: Int64List.fromList([for (final d in days) d.millisecondsSinceEpoch]),
    dates: [for (final d in days.take(7)) dateText(d)],
    today: day.weekday - 1,
  );
}

/// Every routine, and the exercises they are made of.
typedef Routines = ({List<Routine> list, Map<int, Routine> byId, Map<String, Exercise> exercises});

Future<Routines> loadRoutines() async {
  final list = await store.routines();
  return (
    list: list,
    byId: {for (final r in list) r.id: r},
    exercises: await exercisesById([
      for (final r in list)
        for (final e in r.exercises) e.exerciseId,
    ]),
  );
}

/// The names of a week's routines, Monday first; null is rest.
List<String?> weekNames(Week week, Map<int, Routine> routines) => [for (final id in week.days) routines[id]?.name];

/// The week in use, if any.
Future<Week?> activeWeek() async => (await store.weeks()).where((w) => w.active).firstOrNull;
