/// The week in a sheet: every day, and what can be done with it.
library;

import 'package:fit_app/app.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/shapes.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/week/day_sheet.dart';
import 'package:fit_app/week/week.dart';
import 'package:fit_app/week/week_page.dart';
import 'package:fit_app/workout/open_workout.dart';
import 'package:fit_app/workout/routine_page.dart';
import 'package:fit_app/you/past_workout_page.dart';
import 'package:material_ui/material_ui.dart';

/// What the sheet shows of the week Today has read.
typedef WeekShown = ({DateTime today, WeekOverview week, Map<int, Routine> routines, bool running});

/// Picks a workout for [date] instead of what is there, to start now or to put on that date only.
Future<void> somethingElse(BuildContext context, DateTime date, {required bool todays}) async {
  final day = weekdayNames[date.weekday - 1];
  final choice = await pickWorkout(context, title: day, about: 'Only this day changes.', allowEmpty: todays);
  if (choice == null || !context.mounted) return;
  if (choice.routine == null && choice.plan == null) return openWorkout(context);
  final name = choice.routine?.name ?? choice.plan!.title;
  final start = await chooseOption<bool>(
    context,
    title: name,
    options: [
      (true, Icons.play_arrow, 'Start now', null),
      (false, Icons.event, 'Put it on $day', 'Only this date changes'),
    ],
  );
  if (start == null || !context.mounted) return;
  var id = 0;
  if (!await attempt(context, () async => id = await routineOf(choice)) || !context.mounted) return;
  if (start) return openWorkout(context, routineId: id);
  await changeDates(context, () => store.setDate(date: dateText(date), routineId: id));
}

/// Runs a change to what is planned, then has everything read it again.
Future<void> changeDates(BuildContext context, Future<void> Function() change) async {
  if (await attempt(context, change)) dataChanged.value++;
}

enum _Do { today, another, rest, undo, see }

/// What can be done with a day, apart from looking at the workout it has done.
List<(_Do, String)> _options(WeekShown shown, int i) {
  final day = shown.week.days[i];
  final todays = shown.today.weekday - 1;
  final routine = shown.routines[day.routineId];
  final name = weekdayNames[i];
  // A day gone by is not planned again; its missed workout can still be done.
  if (i < todays) return [if (day.missed && !shown.running) (_Do.today, 'Do it today')];
  if (shown.running) return [if (routine != null) (_Do.see, 'See the exercises')];
  return [
    if (routine != null) (_Do.today, 'Do it today'),
    (_Do.another, routine == null ? 'A workout on $name' : 'Another workout on $name'),
    if (routine != null) (_Do.rest, 'Rest on $name'),
    if (day.changed && !day.plannedDone) (_Do.undo, shown.week.week == null ? 'Undo this change' : 'As the week says'),
  ];
}

/// The seven days, then what was chosen about one of them.
Future<void> showWeek(BuildContext context, WeekShown shown) async {
  // -1 is "Change my week".
  final picked = await openSheet<int>(context, (context) => _Week(shown));
  if (picked == null || !context.mounted) return;
  Future<void> open(Widget page) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));
  if (picked < 0) return open(const WeekPage());
  final day = shown.week.days[picked];
  if (day.doneWorkout case final done?) return open(PastWorkoutPage(id: done));
  final routine = shown.routines[day.routineId];
  final chosen = await openSheet<_Do>(context, (context) => _Day(shown, picked));
  if (chosen == null || !context.mounted) return;
  // The date as it was shown, even if midnight passed meanwhile.
  final date = daysFrom(weekStart(shown.today), 7)[picked];
  switch (chosen) {
    case _Do.today:
      return openWorkout(context, routineId: routine!.id);
    case _Do.another:
      return somethingElse(context, date, todays: picked == shown.today.weekday - 1);
    case _Do.rest:
      return changeDates(context, () => store.setDate(date: day.date, routineId: null));
    case _Do.undo:
      return changeDates(context, () => store.clearDate(date: day.date));
    case _Do.see:
      return open(RoutinePage(routine!.id));
  }
}

class _Sheet extends StatelessWidget {
  const _Sheet(this.title, this.children);
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.only(top: 24, bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(padding: const EdgeInsets.fromLTRB(24, 0, 24, 8), child: Lean(title, AppType.sheet, header: true)),
        ...children,
      ],
    ),
  );
}

/// A row of a sheet of the design: at least 56 high, on the margin.
class _Row extends StatelessWidget {
  const _Row({required this.onTap, required this.child});
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: onTap != null,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
            child: Align(alignment: Alignment.centerLeft, heightFactor: 1, child: child),
          ),
        ),
      ),
    ),
  );
}

class _Week extends StatelessWidget {
  const _Week(this.shown);
  final WeekShown shown;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final todays = shown.today.weekday - 1;
    final small = AppType.small.copyWith(color: c.dim);
    final done = {for (final d in shown.week.done) d.day: d};
    Widget row(int i) {
      final day = shown.week.days[i];
      final name = shown.routines[day.routineId]?.name ?? done[i]?.name;
      final finished = day.doneWorkout != null || day.madeUp;
      final says = day.doneWorkout != null
          ? 'done'
          : day.madeUp
          ? 'made up'
          : i == todays
          ? 'today'
          : '';
      final mark = finished
          ? c.hot
          : i == todays && name != null
          ? c.ink
          : name != null
          ? c.planned
          : null;
      final opens = day.doneWorkout != null || _options(shown, i).isNotEmpty;
      return _Row(
        onTap: opens ? () => Navigator.pop(context, i) : null,
        child: Row(
          spacing: 14,
          children: [
            SizedBox(
              width: 22,
              height: 14,
              child: mark == null
                  ? null
                  : DecoratedBox(
                      decoration: ShapeDecoration(color: mark, shape: const SkewBorder()),
                    ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name ?? 'Rest', style: AppType.weight(600, 16).copyWith(color: name == null ? c.dim : null)),
                  Text(weekdayNames[i], style: small),
                ],
              ),
            ),
            if (says.isNotEmpty) Text(says, style: small),
          ],
        ),
      );
    }

    return _Sheet('This week', [
      for (var i = 0; i < 7; i++) row(i),
      if (shown.week.week != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Align(
            alignment: Alignment.centerLeft,
            child: QuietAction('Change my week', () => Navigator.pop(context, -1)),
          ),
        ),
    ]);
  }
}

class _Day extends StatelessWidget {
  const _Day(this.shown, this.day);
  final WeekShown shown;
  final int day;

  @override
  Widget build(BuildContext context) {
    final dim = context.colors.dim;
    final routine = shown.routines[shown.week.days[day].routineId];
    return _Sheet(weekdayNames[day], [
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
        child: Text(routine?.name ?? 'Rest', style: AppType.text.copyWith(color: dim)),
      ),
      for (final (does, label) in _options(shown, day))
        _Row(
          onTap: () => Navigator.pop(context, does),
          child: Text(label, style: AppType.weight(650, 16)),
        ),
      if (!shown.running && day >= shown.today.weekday - 1)
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
          child: Text('Only this ${weekdayNames[day]} changes.', style: AppType.small.copyWith(color: dim)),
        ),
    ]);
  }
}
