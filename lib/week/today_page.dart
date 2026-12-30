import 'dart:async';
import 'dart:math' show max, min;

import 'package:fit_app/app.dart';
import 'package:fit_app/coach/changes.dart';
import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/team/team_page.dart';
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
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/open_workout.dart';
import 'package:fit_app/workout/routine_draft.dart';
import 'package:fit_app/workout/sections.dart';
import 'package:fit_app/workout/routine_page.dart';
import 'package:fit_app/workout/routine_row.dart';
import 'package:fit_app/workout/running_bar.dart';
import 'package:material_ui/material_ui.dart';

typedef _Data = ({
  DateTime today,
  WeekOverview week,

  /// Those of this week, or all of them when no week is in use.
  Routines routines,
  Workout? running,

  /// The workout that made a day of this week done.
  Map<int, DoneWorkout> done,
});

Future<_Data> _load() async {
  final now = today();
  final week = await viewOverview(now);
  return (
    today: now,
    week: week,
    routines: week.week == null ? await loadRoutines() : await routinesWith(week.routines),
    running: await store.activeWorkout(),
    done: {for (final d in week.done) d.day: d},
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

  Timer? _midnight;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _waitForMidnight();
    // A timer may be late after the app was away.
    _lifecycle = AppLifecycleListener(onResume: _newDay);
  }

  @override
  void dispose() {
    _midnight?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  void _waitForMidnight() {
    final now = DateTime.fromMillisecondsSinceEpoch(live.now());
    final until = DateTime(now.year, now.month, now.day + 1).difference(now);
    _midnight?.cancel();
    _midnight = Timer(until + const Duration(seconds: 1), _newDay);
  }

  /// Builds again, which loads again when the date is another one.
  void _newDay() => setState(_waitForMidnight);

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
    of: today(),
    header: const PageTop(title: 'Today'),
    load: _load,
    // Without a week, a date changed today or later in this one shows the week. A past one does not.
    builder: (context, data) =>
        data.week.week == null && !data.week.days.any((d) => d.changed && d.day >= data.today.weekday - 1)
        ? _noWeek(context, data)
        : _week(context, data),
  );

  Widget _week(BuildContext context, _Data data) {
    final shown = _shown(data);
    final days = data.week.days;
    final noWeek = data.week.week == null;
    final routines = noWeek ? data.routines.list : const <Routine>[];
    final top = [
      WeekStrip(
        days,
        names: [for (final d in days) data.routines.byId[d.routineId]?.name],
        selected: shown,
        onTap: (day) => _show(data, day),
      ),
      const ChangeNotes(),
      ..._day(context, data, shown),
      if (noWeek) ..._offerWeek(data.routines),
      if (routines.isNotEmpty) const SectionTitle('My routines'),
    ];
    final bottom = [if (noWeek && data.running == null) _startEmpty(context), const SizedBox(height: 24)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageTop(
          title: weekdayNames[shown],
          action: noWeek ? null : SlantButton('Edit week', () => _open(const WeekPage())),
        ),
        Expanded(child: _list(data, top, routines, bottom)),
        // Another day is being looked at: the way back into the workout stays at hand.
        if (data.running != null && shown != data.today.weekday - 1) const RunningBar(),
      ],
    );
  }

  /// [top], the person's [routines] and [bottom], built as they are reached.
  Widget _list(_Data data, List<Widget> top, List<Routine> routines, List<Widget> bottom) => ListView.builder(
    itemCount: top.length + routines.length + bottom.length,
    itemBuilder: (context, i) {
      if (i < top.length) return top[i];
      final at = i - top.length;
      if (at >= routines.length) return bottom[at - routines.length];
      return RoutineRow(routines[at], exercises: data.routines.exercises);
    },
  );

  Widget _startEmpty(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
    child: SlantButton('Start empty workout', () => openWorkout(context), icon: Icons.add),
  );

  /// Every changed date still ahead, however far, each with a way back.
  List<Widget> _coming(_Data data, {String? except}) => [
    for (final change in data.week.coming)
      if (change.date != except)
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
          child: Row(
            spacing: 16,
            children: [
              Expanded(
                child: Text(
                  '${fullDay(DateTime.parse(change.date), data.today)}: '
                  '${data.routines.byId[change.routineId]?.name ?? 'Rest'}',
                  style: TextStyle(color: context.colors.dim),
                ),
              ),
              TextAction('Undo', () => _change(() => store.clearDate(date: change.date)), end: true),
            ],
          ),
        ),
  ];

  /// A week to make or pick, under a day that was changed without one.
  List<Widget> _offerWeek(Routines routines) {
    Widget padded(Widget child) => Padding(padding: const EdgeInsets.fromLTRB(24, 8, 24, 0), child: child);
    return [
      const SizedBox(height: 16),
      const Say('No week yet. With one you know what to train each day.'),
      if (routines.list.isNotEmpty) padded(SlantButton('Make a week from these', _makeWeek)),
      padded(SlantButton('Pick a ready week', _pickAWeek)),
    ];
  }

  void _pickAWeek() {
    plansPart.value = PlansPart.week;
    homeTab.value = HomeTab.plans.index;
  }

  List<Widget> _day(BuildContext context, _Data data, int shown) {
    final day = data.week.days[shown];
    final todays = data.today.weekday - 1;
    final date = daysFrom(weekStart(data.today), 7)[shown];
    final routine = data.routines.byId[day.routineId];
    final finished = data.done[shown];
    // Today's own workout stays until it is done itself, whatever else was.
    final waiting = routine != null && shown == todays && !day.plannedDone;
    final done = waiting ? null : finished;
    final running = data.running;
    if (running != null && shown == todays) {
      return [..._running(context, running), const TeamEntry(), ..._coming(data)];
    }
    // While a workout runs, another day is only looked at.
    final free = running == null;
    final exercises = data.routines.exercises;
    final other = shown == todays ? 'today' : 'on ${weekdayNames[shown]}';
    final c = context.colors;
    Widget padded(Widget child, {double top = 8}) =>
        Padding(padding: EdgeInsets.fromLTRB(24, top, 24, 0), child: child);
    final missed = data.week.missed;
    final start = !free
        ? null
        : done != null
        ? MainButton('Do it again', () => openWorkout(context, again: done.id))
        : routine != null
        ? MainButton(
            _with(context, 'Start', routine.name),
            () => openWorkout(context, routineId: routine.id),
            icon: Icons.play_arrow,
          )
        : null;
    return [
      if (done != null)
        _Hero(name: done.name, lines: ['Done $other', _amount(done)], picture: done.picture, start: start)
      else if (routine != null)
        _Hero(
          name: routine.name,
          lines: [muscleLine(routine, exercises), routineSummary(routine, exercises)],
          picture: routinePicture(routine, exercises),
          start: start,
        )
      else
        _Hero(
          name: 'Rest',
          lines: [shown == todays && data.week.week != null ? 'Muscles grow today.' : 'Nothing planned.'],
        ),
      if (shown == todays)
        TeamEntry(routine: routine == null || done != null ? null : (name: routine.name, save: () async => routine.id)),
      if (waiting && finished != null)
        padded(Text('Done today: ${finished.name}, ${_amount(finished)}.', style: TextStyle(color: c.dim))),
      // A day gone by is not planned again.
      if (shown >= todays && free)
        padded(
          SlantButton(
            routine == null && done == null ? 'Train anyway' : 'Something else $other',
            () => _somethingElse(data, shown, date),
            icon: Icons.swap_horiz,
          ),
        ),
      // Once its workout is done there is nothing to take back.
      if (day.changed && shown >= todays && !day.plannedDone)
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
      // The day shown has its own line above.
      ..._coming(data, except: day.changed ? day.date : null),
      if (free && shown == todays && (routine == null || done != null) && missed != null)
        padded(
          top: 24,
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${data.routines.byId[data.week.days[missed].routineId]!.name} on ${weekdayNames[missed]} was missed.',
                style: TextStyle(color: c.dim),
              ),
              SlantButton('Do it today', () => openWorkout(context, routineId: data.week.days[missed].routineId)),
            ],
          ),
        ),
      if (done == null && routine == null)
        if (nextWorkout(data.week, data.routines.byId, shown) case final next?)
          NextWorkout(
            next,
            exercises: exercises,
            onTap: () => next.thisWeek ? _show(data, next.day) : _open(RoutinePage(next.routine.id)),
          ),
      if (done == null && routine != null) ...[
        const SectionTitle('What you will do'),
        ...inSections(routine.exercises, (e) => e.section, (entry) {
          final e = exercises[entry.exerciseId];
          return e == null
              ? null
              : PictureRow(
                  line: false,
                  trailing: Icon(Icons.play_arrow_outlined, color: context.colors.dim),
                  picture: pictureId(e),
                  name: e.name,
                  under: workSummary(e, entry),
                  onTap: () => openExercise(context, e.id),
                );
        }),
      ],
    ];
  }

  List<Widget> _running(BuildContext context, Workout running) {
    final sets = [
      for (final e in running.exercises)
        if (e.section == Section.workout) ...e.sets,
    ];
    final current =
        running.exercises.where((e) => e.sets.any((s) => s.id == running.currentSet)).firstOrNull ??
        running.exercises.firstOrNull;
    return [
      _Hero(
        name: running.name,
        lines: ['Running', '${sets.where((s) => s.doneAtMs != null).length} of ${plural(sets.length, 'set')} done'],
        picture: current == null ? null : pictureId(current.exercise),
        start: MainButton(_with(context, 'Continue', running.name), () => openWorkout(context), icon: Icons.play_arrow),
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
    final empty = _startEmpty(context);
    final top = [
      if (running != null) ...[..._running(context, running), const TeamEntry()],
      ..._coming(data),
      if (routines.isEmpty) ...[
        if (running == null)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: ExerciseLine(['dumbbell-bench-press', 'barbell-squat', 'dumbbell-curl'], height: 240),
          ),
        const Say('No week yet. Pick one and you know what to train each day.'),
        padded(MainButton('Pick a week', _pickAWeek)),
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
      if (routines.isNotEmpty) ...[padded(SlantButton('Pick a ready week', _pickAWeek)), if (running == null) empty],
      if (running == null) const TeamEntry(),
      const SizedBox(height: 24),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageTop(title: weekdayNames[data.today.weekday - 1]),
        Expanded(child: _list(data, top, routines, bottom)),
      ],
    );
  }

  Future<void> _makeWeek() async {
    Week? suggested;
    if (!await attempt(context, () async => suggested = await store.suggestWeek()) || !mounted) return;
    await _open(WeekPage(draft: suggested));
  }
}

/// "Start Legs". With large words the name stands right above the button and is not said twice.
String _with(BuildContext context, String does, String name) => isBigText(context) ? does : '$does $name';

/// "12 sets, 45 min"
String _amount(DoneWorkout w) => '${plural(w.sets, 'set')}, ${timeBetween(w.startedMs, w.endedMs)}';

/// The name of the day's workout, what it is, a big picture of how it starts, and [start].
class _Hero extends StatelessWidget {
  const _Hero({required this.name, required this.lines, this.picture, this.start});
  final String name;
  final List<String> lines;
  final String? picture;
  final Widget? start;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final screen = MediaQuery.sizeOf(context);
    final big = isBigText(context);
    final said = [
      for (final line in lines)
        if (line.isNotEmpty) Text(line, style: TextStyle(color: c.dim)),
    ];
    Widget? image(double? width, double height) => picture == null
        ? null
        : ExcludeSemantics(
            child: SizedBox(width: width, height: height, child: ExerciseImage(picture!, large: true)),
          );
    final button = start == null ? null : Padding(padding: const EdgeInsets.fromLTRB(24, 8, 24, 0), child: start);
    final Widget top;
    if (big) {
      // With large words the start button matters most, so it comes right under the name.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(padding: const EdgeInsets.fromLTRB(24, 16, 24, 0), child: BigName(name)),
          ?button,
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: said),
          ),
          // A short phone has no room for it.
          if (screen.height >= 700) ?image(double.infinity, 200),
        ],
      );
    } else {
      // A short phone gets a smaller picture, so the start button stays on the screen.
      // A long name takes two lines, so its picture is smaller too.
      final height = (screen.height - 452).clamp(232.0, 328.0) - (name.length > 12 ? 202 : 136);
      top = Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            BigName(name),
            const SizedBox(height: 8),
            ...said,
            // It moves, so it has its own room under the words.
            if (image(min(290, screen.width - 48), max(96.0, height)) case final shown?)
              SizedBox(
                width: double.infinity,
                child: Align(alignment: Alignment.centerRight, child: shown),
              )
            else
              const SizedBox(height: 64),
          ],
        ),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [top, ?button]);
  }
}
