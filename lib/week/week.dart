/// The calendar week as the app shows it, and the routines its days point at.
library;

import 'package:fit_app/library/wording.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/parts.dart';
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

/// The seven days of the week of [day] as the core asks for them.
({Int64List dayStartsMs, List<String> dates, int today}) _weekOf(DateTime day) {
  final days = daysFrom(weekStart(day), 8);
  return (
    dayStartsMs: Int64List.fromList([for (final d in days) d.millisecondsSinceEpoch]),
    dates: [for (final d in days.take(7)) dateText(d)],
    today: day.weekday - 1,
  );
}

/// The seven dates of the week of [day], Monday first.
List<String> weekDates(DateTime day) => _weekOf(day).dates;

/// What the week of [day] holds, Monday first.
Future<List<DayPlan>> viewWeek(DateTime day) {
  final week = _weekOf(day);
  return store.weekView(dayStartsMs: week.dayStartsMs, dates: week.dates, today: week.today);
}

/// The same with everything Today shows of it.
Future<WeekOverview> viewOverview(DateTime day) {
  final week = _weekOf(day);
  final after = daysFrom(weekStart(day), 14).skip(7);
  return store.weekOverview(
    dayStartsMs: week.dayStartsMs,
    dates: week.dates,
    nextDates: [for (final d in after) dateText(d)],
    today: week.today,
    // [day] may be that of an earlier workout.
    now: dateText(today()),
  );
}

/// Every routine, and the exercises they are made of.
typedef Routines = ({List<Routine> list, Map<int, Routine> byId, Map<String, Exercise> exercises});

Future<Routines> loadRoutines() async => routinesWith(await store.routines());

/// [list] with its exercises looked up.
Future<Routines> routinesWith(List<Routine> list) async => (
  list: list,
  byId: {for (final r in list) r.id: r},
  exercises: await exercisesById([
    for (final r in list)
      for (final e in r.exercises) e.exerciseId,
  ]),
);

/// The names of a week's routines, Monday first; null is rest.
List<String?> weekNames(Week week, Map<int, Routine> routines) => [for (final id in week.days) routines[id]?.name];

/// "Mon, Wed, Fri": the days with a workout, or null when no day has one.
String? daysOf(List<Object?> days) {
  final names = [
    for (var i = 0; i < 7; i++)
      if (days[i] != null) weekdayNames[i].substring(0, 3),
  ];
  return names.isEmpty ? null : names.join(', ');
}

/// Whether [days] has workouts on exactly the days [on].
bool listedDays(List<int?> days, List<bool> on) => Iterable<int>.generate(7).every((i) => (days[i] != null) == on[i]);

/// The week in use, if any.
Future<Week?> activeWeek() async => (await store.weeks()).where((w) => w.active).firstOrNull;

/// A day with a workout still ahead.
typedef Next = ({int day, Routine routine, bool thisWeek});

/// The first workout after the day [from], in this week or the one after, as the core chose it.
Next? nextWorkout(WeekOverview week, Map<int, Routine> routines, int from) => switch (week.next[from]) {
  final next? => (day: next.day, routine: routines[next.routineId]!, thisWeek: next.thisWeek),
  null => null,
};

/// The days of [week] that have a bar: those with a workout, planned or done.
List<DayPlan> barDays(WeekOverview week) => [
  for (final d in week.days)
    if (d.routineId != null || d.doneWorkout != null || d.madeUp) d,
];

/// Their bars. [todays] is the day that stands out.
List<DayBar> barMarks(List<DayPlan> days, int todays) => [
  for (final d in days) (day: weekdayNames[d.day], done: d.doneWorkout != null || d.madeUp, today: d.day == todays),
];
