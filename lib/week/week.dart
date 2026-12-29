/// The calendar week as the app shows it, and the routines its days point at.
library;

import 'package:fit_app/library/wording.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/rows.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:material_ui/material_ui.dart';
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

/// A day with a workout still ahead.
typedef Next = ({int day, Routine routine, bool thisWeek});

/// The first workout after the day [from], in this week or the one after.
Next? nextWorkout(List<DayPlan> days, Week week, Map<int, Routine> routines, int from) {
  for (var ahead = 1; ahead <= 7; ahead++) {
    final day = (from + ahead) % 7;
    final thisWeek = from + ahead < 7;
    final routine = routines[thisWeek ? days[day].routineId : week.days[day]];
    if (routine != null) return (day: day, routine: routine, thisWeek: thisWeek);
  }
  return null;
}

/// "Next, Friday" and what it holds.
class NextWorkout extends StatelessWidget {
  const NextWorkout(this.next, {super.key, required this.exercises, this.onTap});
  final Next next;
  final Map<String, Exercise> exercises;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionTitle('Next, ${weekdayNames[next.day]}'),
      DayRow(
        name: next.routine.name,
        under: routineSummary(next.routine),
        picture: routinePicture(next.routine, exercises),
        pictureFirst: true,
        trailing: onTap == null ? null : Icons.chevron_right,
        onTap: onTap,
      ),
    ],
  );
}
