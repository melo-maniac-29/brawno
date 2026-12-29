import 'dart:math';

import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/rows.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/week/day_sheet.dart';
import 'package:fit_app/week/week.dart';
import 'package:fit_app/week/week_page.dart';
import 'package:fit_app/week/week_strip.dart';
import 'package:fit_app/workout/open_workout.dart';
import 'package:fit_app/workout/routine_draft.dart';
import 'package:fit_app/workout/routine_page.dart';
import 'package:fit_app/workout/routine_row.dart';
import 'package:material_ui/material_ui.dart';

typedef _Data = ({
  DateTime today,
  Week? week,
  List<DayPlan> days,
  Routines routines,
  Workout? running,

  /// The workout that made a day of this week done.
  Map<int, Workout> done,
});

Future<_Data> _load() async {
  final now = today();
  final days = await viewWeek(now);
  return (
    today: now,
    week: await activeWeek(),
    days: days,
    routines: await loadRoutines(),
    running: await store.activeWorkout(),
    done: {
      for (final d in days)
        if (d.doneWorkout case final id?) d.day.toInt(): await store.workout(id: id),
    },
  );
}

/// What to train today, and the rest of the week around it.
class TodayPage extends StatefulWidget {
  const TodayPage({super.key});

  @override
  State<TodayPage> createState() => _TodayPageState();
}

class _TodayPageState extends State<TodayPage> {
  /// The day being looked at, and the date it was picked on: another day starts with today again.
  (int, DateTime)? _picked;

  int _shown(_Data data) => switch (_picked) {
    (final day, final on) when on == data.today => day,
    _ => data.today.weekday - 1,
  };

  void _show(_Data data, int day) => setState(() => _picked = (day, data.today));

  Future<void> _open(Widget page) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

  /// Runs a change to what is planned, then reads it all again.
  Future<void> _change(Future<void> Function() change) async {
    if (await attempt(context, change)) dataChanged.value++;
  }

  @override
  Widget build(BuildContext context) => Loader(
    header: const TabTop('Today'),
    load: _load,
    builder: (context, data) => data.week == null ? _noWeek(context, data) : _week(context, data),
  );

  Widget _week(BuildContext context, _Data data) {
    final shown = _shown(data);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TabTop(weekdayNames[shown], action: SideButton('Edit week', () => _open(const WeekPage()))),
        Expanded(
          child: ListView(
            children: [
              WeekStrip(
                data.days,
                names: [for (final d in data.days) data.routines.byId[d.routineId]?.name],
                selected: shown,
                onTap: (day) => _show(data, day),
              ),
              ..._day(context, data, shown),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _day(BuildContext context, _Data data, int shown) {
    final day = data.days[shown];
    final todays = data.today.weekday - 1;
    final date = daysFrom(weekStart(data.today), 7)[shown];
    final routine = data.routines.byId[day.routineId];
    final done = data.done[shown];
    final running = data.running;
    if (running != null) return _running(context, running);
    final exercises = data.routines.exercises;
    final other = shown == todays ? 'today' : 'on ${weekdayNames[shown]}';
    final c = context.colors;
    Widget padded(Widget child, {double top = 8}) =>
        Padding(padding: EdgeInsets.fromLTRB(24, top, 24, 0), child: child);
    final missed = data.days.where((d) => d.missed && data.routines.byId[d.routineId] != null).firstOrNull;
    return [
      if (done != null)
        _Hero(
          name: done.name,
          lines: [
            'Done $other',
            '${plural(done.exercises.expand((e) => e.sets).where((s) => s.doneAtMs != null).length, 'set')}, '
                '${minutesText(Duration(milliseconds: (done.endedMs ?? done.startedMs) - done.startedMs))}',
          ],
          picture: done.exercises.isEmpty ? null : pictureId(done.exercises.first.exercise),
        )
      else if (routine != null)
        _Hero(
          name: routine.name,
          lines: [routineMuscles(routine, exercises), routineSummary(routine)],
          picture: routinePicture(routine, exercises),
        )
      else
        _Hero(name: 'Rest', lines: [shown == todays ? 'Muscles grow today.' : 'Nothing planned.']),
      if (done != null)
        padded(MainButton('Do it again', () => openWorkout(context, again: done.id)))
      else if (routine != null)
        padded(
          MainButton(
            'Start ${routine.name}',
            () => openWorkout(context, routineId: routine.id),
            icon: Icons.play_arrow,
          ),
        ),
      // A day gone by is not planned again.
      if (shown >= todays)
        padded(
          SideButton(
            routine == null && done == null ? 'Train anyway' : 'Something else $other',
            () => _somethingElse(data, shown, date),
            leading: Icons.swap_horiz,
          ),
        ),
      if (day.changed && shown >= todays)
        padded(
          Row(
            spacing: 16,
            children: [
              Expanded(
                child: Text('Only this date is changed.', style: TextStyle(color: c.dim)),
              ),
              TextAction('Undo', () => _change(() => store.clearDate(date: day.date)), end: true),
            ],
          ),
        ),
      if (shown == todays && (routine == null || done != null) && missed != null)
        padded(
          top: 24,
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${data.routines.byId[missed.routineId]!.name} on ${weekdayNames[missed.day]} was missed.',
                style: TextStyle(color: c.dim),
              ),
              SideButton('Do it today', () => openWorkout(context, routineId: missed.routineId)),
            ],
          ),
        ),
      if (done == null && routine == null) ..._next(context, data, shown),
      if (done == null && routine != null) ...[
        const SectionTitle('What you will do'),
        for (final entry in routine.exercises)
          if (exercises[entry.exerciseId] case final e?)
            ExerciseRow(
              picture: pictureId(e),
              name: e.name,
              under: workSummary(e, entry),
              onTap: () => openExercise(context, e.id),
            ),
      ],
    ];
  }

  /// The next day with a workout, in this week or the one after.
  List<Widget> _next(BuildContext context, _Data data, int shown) {
    for (var ahead = 1; ahead <= 7; ahead++) {
      final day = (shown + ahead) % 7;
      final thisWeek = shown + ahead < 7;
      final routine = data.routines.byId[thisWeek ? data.days[day].routineId : data.week!.days[day]];
      if (routine == null) continue;
      return [
        SectionTitle('Next, ${weekdayNames[day]}'),
        DayRow(
          name: routine.name,
          under: routineSummary(routine),
          picture: routinePicture(routine, data.routines.exercises),
          pictureFirst: true,
          trailing: Icons.chevron_right,
          onTap: () => thisWeek ? _show(data, day) : _open(RoutinePage(routine.id)),
        ),
      ];
    }
    return const [];
  }

  List<Widget> _running(BuildContext context, Workout running) {
    final sets = [for (final e in running.exercises) ...e.sets];
    final current =
        running.exercises.where((e) => e.sets.any((s) => s.id == running.currentSet)).firstOrNull ??
        running.exercises.firstOrNull;
    return [
      _Hero(
        name: running.name,
        lines: ['Running', '${sets.where((s) => s.doneAtMs != null).length} of ${plural(sets.length, 'set')} done'],
        picture: current == null ? null : pictureId(current.exercise),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
        child: MainButton('Continue ${running.name}', () => openWorkout(context), icon: Icons.play_arrow),
      ),
    ];
  }

  Future<void> _somethingElse(_Data data, int shown, DateTime date) async {
    final todays = shown == data.today.weekday - 1;
    final choice = await pickWorkout(
      context,
      title: weekdayNames[shown],
      about: 'Only this day changes.',
      allowEmpty: todays,
    );
    if (choice == null || !mounted) return;
    if (choice.routine == null && choice.plan == null) return openWorkout(context);
    final name = choice.routine?.name ?? choice.plan!.title;
    final start = await chooseOption<bool>(
      context,
      title: name,
      options: [
        (true, Icons.play_arrow, 'Start now', null),
        (false, Icons.event, 'Put it on ${weekdayNames[shown]}', 'Only this date changes'),
      ],
    );
    if (start == null || !mounted) return;
    var id = 0;
    if (!await attempt(context, () async => id = await routineOf(choice)) || !mounted) return;
    if (start) return openWorkout(context, routineId: id);
    await _change(() => store.setDate(date: dateText(date), routineId: id));
  }

  /// Without a week: the person's routines, or an invitation to pick a week.
  Widget _noWeek(BuildContext context, _Data data) {
    final routines = data.routines.list;
    final running = data.running;
    Widget padded(Widget child) => Padding(padding: const EdgeInsets.fromLTRB(24, 8, 24, 0), child: child);
    void pickAWeek() {
      plansPart.value = PlansPart.week;
      homeTab.value = HomeTab.plans.index;
    }

    final empty = padded(SideButton('Start empty workout', () => openWorkout(context), leading: Icons.add));
    final top = [
      if (running != null) ..._running(context, running),
      if (routines.isEmpty) ...[
        if (running == null)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: ExerciseLine(['dumbbell-bench-press', 'barbell-squat', 'dumbbell-curl'], height: 240),
          ),
        const Say('No week yet. Pick one and you know what to train each day.'),
        padded(MainButton('Pick a week', pickAWeek)),
        if (running == null) empty,
      ] else ...[
        if (running == null) ...[
          const Say('Your routines. Make a week of them to see what to train each day.'),
          padded(MainButton('Make a week from these', _makeWeek)),
        ],
        const SectionTitle('My routines'),
      ],
    ];
    final bottom = [
      if (routines.isNotEmpty) ...[padded(SideButton('Pick a ready week', pickAWeek)), if (running == null) empty],
      const SizedBox(height: 24),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TabTop(weekdayNames[data.today.weekday - 1]),
        Expanded(
          child: ListView.builder(
            itemCount: top.length + routines.length + bottom.length,
            itemBuilder: (context, i) {
              if (i < top.length) return top[i];
              final at = i - top.length;
              if (at >= routines.length) return bottom[at - routines.length];
              return RoutineRow(routines[at], exercises: data.routines.exercises);
            },
          ),
        ),
      ],
    );
  }

  Future<void> _makeWeek() async {
    Week? suggested;
    if (!await attempt(context, () async => suggested = await store.suggestWeek()) || !mounted) return;
    await _open(WeekPage(draft: suggested));
  }
}

/// The name of the day's workout, what it is, and a big picture of how it starts.
class _Hero extends StatelessWidget {
  const _Hero({required this.name, required this.lines, this.picture});
  final String name;
  final List<String> lines;
  final String? picture;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final screen = MediaQuery.sizeOf(context);
    final words = [
      _BigName(name),
      const SizedBox(height: 8),
      for (final line in lines)
        if (line.isNotEmpty) Text(line, style: TextStyle(color: c.dim)),
    ];
    Widget? image(double? width, double height) => picture == null
        ? null
        : ExcludeSemantics(
            child: SizedBox(width: width, height: height, child: ExerciseImage(picture!, large: true)),
          );
    if (isBigText(context)) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
        // On a short phone the start button matters more than the picture.
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [...words, if (screen.height >= 700) ?image(double.infinity, 200)],
        ),
      );
    }
    // A short phone gets a smaller picture, so the start button stays on the screen.
    final height = picture == null ? 200.0 : (screen.height - 452).clamp(232.0, 328.0);
    return ClipRect(
      child: SizedBox(
        height: height,
        child: Stack(
          children: [
            // A long name takes two lines, so its picture is smaller.
            if (image(min(290, screen.width - 40), height - (name.length > 12 ? 150 : 108)) case final shown?)
              Positioned(right: -18, bottom: 0, child: shown),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: words),
            ),
          ],
        ),
      ),
    );
  }
}

/// The name as large as it can be without breaking a word.
class _BigName extends StatelessWidget {
  const _BigName(this.name);
  final String name;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    // Already huge.
    maxScaleFactor: 1.3,
    child: LayoutBuilder(
      builder: (context, size) {
        final wanted = name.length > 9 ? 42.0 : 60.0;
        final style = Theme.of(context).textTheme.displaySmall!
            .copyWith(fontSize: wanted, letterSpacing: wanted * -0.035);
        final scaler = MediaQuery.textScalerOf(context);
        var widest = 0.0;
        for (final word in name.split(' ')) {
          final painter = TextPainter(
            text: TextSpan(text: word, style: style),
            textDirection: TextDirection.ltr,
            textScaler: scaler,
          )..layout();
          widest = max(widest, painter.width);
          painter.dispose();
        }
        // A little room to spare, as the lean reaches past the measured width.
        final fit = min(1.0, (size.maxWidth - 8) / widest);
        return Semantics(
          header: true,
          child: Text(
            name,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: style.copyWith(fontSize: wanted * fit, height: 1.05),
          ),
        );
      },
    ),
  );
}
