import 'dart:async';

import 'package:fit_app/team/session.dart';
import 'package:fit_app/ui/sheet.dart';
import 'package:fit_app/you/past_workout_page.dart';
import 'package:fit_app/plans/single_page.dart';
import 'package:fit_app/meet/notes.dart';
import 'package:fit_app/meet/meet_page.dart';
import 'package:fit_app/meet/meet.dart';
import 'package:fit_app/app.dart';
import 'package:fit_app/coach/changes.dart';
import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/library/how.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/team/entry.dart';
import 'package:fit_app/team/wire.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/workout/routine_draft.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/week/week.dart';
import 'package:fit_app/week/week_page.dart';
import 'package:fit_app/week/week_sheet.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/open_workout.dart';
import 'package:fit_app/workout/routine_page.dart';
import 'package:fit_app/workout/set_name.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

typedef _Data = ({
  DateTime today,
  WeekOverview week,

  /// Those of this week, or all of them when no week is in use.
  Routines routines,
  Workout? running,

  /// The latest finished workout.
  WorkoutSummary? last,

  /// What each routine shown would offer, for each exercise of its workout part.
  Map<int, List<int?>> weights,
  bool lighter,

  /// How many workouts are finished, warm-ups alone not counted.
  int count,
});

/// After this long without a workout the page says so.
const _away = 21;

/// "three weeks", "two months": how long it was, as one says it.
String awayWords(int days) {
  const words = [
    'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten', 'eleven', 'twelve', //
  ];
  if (days < 56) return '${words[days ~/ 7 - 1]} weeks';
  if (days >= 365) return 'a year';
  return '${words[(days / 30.4).round().clamp(2, 12) - 1]} months';
}

/// Whole days between two dates, whatever the clocks did.
int _daysBetween(DateTime from, DateTime to) =>
    DateTime.utc(to.year, to.month, to.day).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

/// What to train today.
class TodayPage extends StatefulWidget {
  const TodayPage({super.key});

  /// The day the name last rose, so it does that once a day.
  @visibleForTesting
  static DateTime? risen;

  @override
  State<TodayPage> createState() => _TodayPageState();
}

class _TodayPageState extends State<TodayPage> with SingleTickerProviderStateMixin {
  /// The date and routine the old weights were chosen for, after a long time away.
  (DateTime, int)? _full;

  /// Whether the name rises on this visit.
  bool? _rises;

  /// The days of the week that had their workout when last read, and which week that was.
  ({String week, Set<int> done})? _done;

  /// Fills the bar of a day whose workout was just finished.
  late final _fill = AnimationController(vsync: this, duration: const Duration(milliseconds: 400), value: 1);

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
    _fill.dispose();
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

  Future<_Data> _load() async {
    final now = today();
    await store.forgetDatesAhead(today: dateText(now));
    final week = await viewOverview(now);
    final routines = week.week == null ? await loadRoutines() : await routinesWith(week.routines);
    final running = await store.activeWorkout();
    final last = (await store.workouts(limit: 1)).firstOrNull;
    final routine = routines.byId[week.days[now.weekday - 1].routineId];
    // After a long time away the day is lighter, unless the old weights are wanted.
    final away = last != null && _daysBetween(dayOf(last.endedMs), now) >= _away;
    final lighter = routine != null && away && _full != (now, routine.id);
    // Of every routine whose exercises may be listed: today's, a missed day's, the next.
    final missed = week.missed;
    final weights = <int, List<int?>>{
      for (final id in {
        ?routine?.id,
        if (missed != null) ?routines.byId[week.days[missed].routineId]?.id,
        ?nextWorkout(week, routines.byId, now.weekday - 1)?.routine.id,
      })
        id: await store.offeredWeights(routineId: id, lighter: lighter && id == routine.id),
    };
    _rises ??= TodayPage.risen != now;
    TodayPage.risen = now;
    final done = (week: week.days.first.date, done: {for (final d in week.done) d.day});
    final before = _done;
    if (mounted && before?.week == done.week && done.done.difference(before!.done).contains(now.weekday - 1)) {
      unawaited(_fill.forward(from: 0));
    }
    _done = done;
    return (
      today: now,
      week: week,
      routines: routines,
      running: running,
      last: last,
      weights: weights,
      lighter: lighter,
      count: (await store.workouts(limit: 1000000)).where((w) => w.counts).length,
    );
  }

  Future<void> _open(Widget page) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) => Loader(
    of: (today(), _full),
    load: _load,
    // A running workout can be gone on with all the same.
    failed: (message, again) => ListenableBuilder(
      listenable: live,
      builder: (context, _) => _Layout(
        title: _title('That did not load'),
        about: const ['Your workouts are safe on this phone. Try once more.'],
        button: live.workout == null
            ? BigButton('Try again', again)
            : BigButton('Keep training', () => openWorkout(context)),
        action: live.workout == null ? null : QuietAction('Try again', again, centred: true),
      ),
    ),
    // It counts the minutes of a running workout.
    builder: (context, data) => ListenableBuilder(
      listenable: meets ?? live,
      builder: (context, _) => LiveBuilder(builder: (context) => _page(context, data)),
    ),
  );

  Widget _page(BuildContext context, _Data data) {
    if (data.running case final running?) return _running(context, data, running);
    if (_planned(data) case final meet?) return _together(context, data, meet);
    // Without a week, a date changed today or later in this one shows the week. A past one does not.
    final noWeek = data.week.week == null;
    if (noWeek && !data.week.days.any((d) => d.changed && d.day >= data.today.weekday - 1)) {
      return _noPlan(context, data);
    }
    final todays = data.today.weekday - 1;
    final day = data.week.days[todays];
    final routine = data.routines.byId[day.routineId];
    final finished = data.week.done.where((d) => d.day == todays).firstOrNull;
    // Today's own workout stays until it is done itself, whatever else was.
    if (routine != null && !day.plannedDone) return _training(context, data, day, routine, finished);
    if (finished != null) return _finished(context, data, day, finished);
    // Before anything was ever trained, a day without a workout is no day of rest yet.
    final ahead = data.last == null && routine == null ? nextWorkout(data.week, data.routines.byId, todays) : null;
    if (ahead != null) return _firstDay(context, data, day, ahead);
    return _rest(context, data, day);
  }

  /// The planned workout that stands on today: until it is done, or long over.
  Meet? _planned(_Data data) {
    final now = live.now();
    for (final meet in meets?.on(data.today) ?? const <Meet>[]) {
      final at = meets!.startOn(meet, data.today)!;
      final done = data.week.done.any(
        (d) => d.day == data.today.weekday - 1 && d.startedMs >= at - alertBefore.inMilliseconds,
      );
      if (!done && at + const Duration(hours: 6).inMilliseconds > now) return meet;
    }
    return null;
  }

  Widget _together(BuildContext context, _Data data, Meet meet) {
    final at = meets!.startOn(meet, data.today)!;
    final names = meet.withMe(meets!.me, at);
    final own = data.routines.byId[data.week.days[data.today.weekday - 1].routineId];
    final there = meet.started(meets!.me, at);
    return _Layout(
      bars: _bars(context, data),
      at: 'At ${timeOfDayText(at)}${names.isEmpty ? '' : ', with ${namesOf(names)}'}',
      title: _title(meet.title),
      about: [
        if (names.isEmpty) 'Nobody else has said yes yet.',
        if (there.isNotEmpty) '${namesOf(there)} ${there.length == 1 ? 'has' : 'have'} started.',
      ],
      // My own workout of that name has my weights; any other is shown as whoever asked made it.
      rows: own != null && own.name == meet.title
          ? _exercises(data, own)
          : _MeetExercises(meet, () => _open(MeetPage(meet.id)), key: ValueKey((meet.id, meet.planVersion))),
      button: BigButton('Start together', () => startMeet(context, meet, at)),
      action: QuietAction('Who is coming', () => _open(MeetPage(meet.id)), centred: true),
      second: QuietAction(
        'Something else',
        () => own == null ? somethingElse(context, _date(data), todays: true) : openWorkout(context, routineId: own.id),
        centred: true,
      ),
    );
  }

  DateTime _date(_Data data) => daysFrom(weekStart(data.today), 7)[data.today.weekday - 1];

  /// The exercises of [routine], one a line. Five and the rest by number where there are many.
  Widget _exercises(_Data data, Routine routine, {bool quiet = false}) {
    final known = data.routines.exercises;
    final work = [
      for (final e in routine.exercises)
        if (e.section == Section.workout) e,
    ];
    final shown = work.length > 6 ? 5 : work.length;
    final offered = data.weights[routine.id] ?? const <int?>[];
    final today = data.routines.byId[data.week.days[data.today.weekday - 1].routineId]?.id == routine.id;
    return _Rows(
      rows: [
        for (final (i, entry) in work.take(shown).indexed)
          if (known[entry.exerciseId] case final exercise?)
            _ExerciseLine(
              listName(exercise),
              workSummary(exercise, data.lighter && today ? _lighterEntry(entry) : entry),
              _weight(exercise, offered.elementAtOrNull(i)),
              () => openExercise(context, exercise.id),
              quiet: quiet,
            ),
      ],
      total: work.length,
      onMore: () => _open(RoutinePage(routine.id)),
    );
  }

  /// As the core makes a day lighter: the last of three or more working sets goes.
  static RoutineExercise _lighterEntry(RoutineExercise e) {
    final working = [
      for (final (i, set) in e.sets.indexed)
        if (set.setType != SetType.warmUp) i,
    ];
    if (working.length < 3) return e;
    return RoutineExercise(
      section: e.section,
      exerciseId: e.exerciseId,
      notes: e.notes,
      sets: [...e.sets]..removeAt(working.last),
      alternatives: e.alternatives,
    );
  }

  /// "Warm-up, 6 exercises, stretch, about 40 min".
  String _holds(_Data data, Routine routine) =>
      '${_parts(routine)}, about ${routineMinutes(routine, data.routines.exercises)}\u00a0min';

  Widget _training(BuildContext context, _Data data, DayPlan day, Routine routine, DoneWorkout? other) {
    final first = data.last == null;
    final since = first ? 0 : _daysBetween(dayOf(data.last!.endedMs), data.today);
    final back = since >= _away;
    final minutes = routineMinutes(routine, data.routines.exercises);
    final noWeights = (data.weights[routine.id] ?? const <int?>[]).every((g) => g == null);
    return _Layout(
      bars: _bars(context, data),
      // The day, and which workout of all this will be: the count is what one comes back for.
      at: '${weekdayNames[data.today.weekday - 1]}. ${first ? 'Your first workout.' : 'Your workout ${data.count + 1}.'}',
      title: _title(back ? 'Good to have you back' : routine.name),
      about: [
        if (first)
          'About $minutes min. Brawno shows you every step.'
        else if (!back)
          _holds(data, routine)
        else
          '${data.lighter ? 'After ${awayWords(since)}, start easy: less weight, one set less.' : 'With your old weights.'} '
              'Today is ${routine.name}, about $minutes min.',
      ],
      extra: _lines(context, data, day, other: other),
      rows: _exercises(data, routine),
      after: first && noWeights ? 'No weights yet. You choose them as you go; too light is fine today.' : null,
      button: BigButton(
        back && data.lighter ? 'Start lighter' : 'Start',
        () => openWorkout(context, routineId: routine.id, lighter: data.lighter),
      ),
      action: first
          ? QuietAction('See the exercises', () => _open(RoutinePage(routine.id)), centred: true)
          : back && data.lighter
          ? QuietAction('Use my old weights', () => setState(() => _full = (data.today, routine.id)), centred: true)
          : QuietAction('Something else', () => _otherwise(context, data, routine), centred: true),
      // The first day and the day back have their own word first; the rest of the choices stay.
      second: first || (back && data.lighter)
          ? QuietAction('Something else', () => _otherwise(context, data, routine), centred: true)
          : null,
    );
  }

  /// What else one may do on a day with a workout.
  Future<void> _otherwise(BuildContext context, _Data data, Routine routine) async {
    final date = _date(data);
    final todays = data.today.weekday - 1;
    final tomorrow = todays < 6 ? data.week.days[todays + 1] : null;
    final old = data.last != null && _daysBetween(dayOf(data.last!.endedMs), data.today) >= _away;
    // What the core keeps on a shorter day: the first of the workout, the parts around it whole.
    final work = [
      for (final e in routine.exercises)
        if (e.section == Section.workout) e,
    ];
    final shorter = Routine(
      id: routine.id,
      name: routine.name,
      exercises: [
        for (final e in routine.exercises)
          if (e.section != Section.workout || work.indexOf(e) < _short) e,
      ],
    );
    final choice = await openSheet<_Else>(
      context,
      (context) => SheetPage('Something else today', [
        for (final (i, (does, name, under)) in [
          if (work.length > _short)
            (
              _Else.shorter,
              'A shorter one today',
              'Only the first $_short exercises, about ${routineMinutes(shorter, data.routines.exercises)}\u00a0min',
            ),
          // At most four, in the order of a bad day. Another workout is in Plans and behind the week
          // above; training together is in Friends.
          if (!data.lighter) (_Else.lighter, 'A lighter one today', 'Less weight, one set less'),
          if (tomorrow != null && tomorrow.routineId == null && !tomorrow.changed)
            (_Else.move, 'Move it to tomorrow', '${weekdayNames[todays + 1]} has nothing yet'),
          (_Else.rest, 'Rest today', 'Only this date changes'),
        ].indexed)
          ValueRow(name, under: under, forward: true, line: i > 0, onTap: () => Navigator.pop(context, does)),
      ]),
    );
    if (choice == null || !context.mounted) return;
    switch (choice) {
      case _Else.shorter:
        return openWorkout(context, routineId: routine.id, lighter: data.lighter, shorter: true);
      case _Else.rest:
        return changeDates(context, () => store.setDate(date: dateText(date), routineId: null));
      case _Else.move:
        return changeDates(
          context,
          () => store.setDates(
            changes: [
              DateChange(date: dateText(date), routineId: null),
              DateChange(date: tomorrow!.date, routineId: routine.id),
            ],
          ),
        );
      case _Else.lighter:
        // Back from a long break the page shows the lighter day first; on any other day it starts.
        if (old) return setState(() => _full = null);
        return openWorkout(context, routineId: routine.id, lighter: true);
    }
  }

  /// "Warm-up, 6 exercises, stretch".
  String _parts(Routine routine) {
    bool has(Section part) => routine.exercises.any((e) => e.section == part);
    return [
      if (has(Section.warmUp)) 'Warm-up',
      plural(mainPart(routine).length, 'exercise'),
      if (has(Section.stretch)) 'stretch',
    ].join(', ');
  }

  /// The plan has its first workout on a later day. It can be done now instead, and is then moved
  /// here, so that nobody does the same one twice in two days.
  Widget _firstDay(BuildContext context, _Data data, DayPlan day, Next next) {
    final routine = next.routine;
    final date = daysFrom(weekStart(data.today), 14)[next.day + (next.thisWeek ? 0 : 7)];
    final tomorrow = DateTime(data.today.year, data.today.month, data.today.day + 1);
    return _Layout(
      bars: _bars(context, data),
      title: _title(routine.name),
      about: [
        'Your first workout is ${dateText(date) == dateText(tomorrow) ? 'tomorrow' : 'on ${weekdayNames[next.day]}'}.',
        'Or do it now instead. We show you every step.',
        _holds(data, routine),
      ],
      extra: _lines(context, data, day),
      rows: _exercises(data, routine),
      button: BigButton(
        'Do it now',
        () => openWorkout(
          context,
          routineId: routine.id,
          onRunning: () => changeDates(
            context,
            () => store.setDates(
              changes: [
                DateChange(date: dateText(data.today), routineId: routine.id),
                DateChange(date: dateText(date), routineId: null),
              ],
            ),
          ),
        ),
      ),
      action: QuietAction('See the exercises', () => _open(RoutinePage(routine.id)), centred: true),
    );
  }

  String _weight(Exercise exercise, int? grams) {
    if (grams == null || exercise.kind == Kind.bodyweightReps || noWeightAdded(exercise.kind, grams)) return '';
    final pounds = settings.value.pounds;
    final what = switch (exercise.kind) {
      Kind.bodyweightAdded => ' extra',
      Kind.bodyweightAssisted => ' help',
      _ => '',
    };
    return '${formatWeight(grams, pounds: pounds)} ${weightUnit(pounds: pounds)}$what';
  }

  /// The next workout under a day that has none left: its day, and what it holds, quieter.
  List<Widget> _ahead(_Data data) {
    final next = nextWorkout(data.week, data.routines.byId, data.today.weekday - 1);
    if (next == null) return const [];
    return [
      const SizedBox(height: 28),
      _Heading('Next, on ${weekdayNames[next.day]}'),
      _exercises(data, next.routine, quiet: true),
    ];
  }

  /// "Next: Legs, on Saturday, about 30 min."
  String? _nextWords(_Data data, {bool minutes = true}) {
    final next = nextWorkout(data.week, data.routines.byId, data.today.weekday - 1);
    if (next == null) return null;
    final long = minutes ? ', about ${routineMinutes(next.routine, data.routines.exercises)} min' : '';
    return 'Next: ${next.routine.name}, on ${weekdayNames[next.day]}$long.';
  }

  Widget _finished(BuildContext context, _Data data, DayPlan day, DoneWorkout done) {
    final next = _nextWords(data, minutes: false);
    return _Layout(
      bars: _bars(context, data),
      title: _title('Done for today'),
      about: ['${done.name}, ${timeBetween(done.startedMs, done.endedMs)}.${next == null ? '' : ' $next'}'],
      extra: _lines(context, data, day),
      rows: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (day.doneWorkout case final id?)
            _Rows(
              rows: [
                ValueRow(
                  plural(done.sets, 'set'),
                  under: 'See what you did',
                  forward: true,
                  side: 0,
                  onTap: () => _open(PastWorkoutPage(id: id)),
                ),
              ],
            ),
          ..._ahead(data),
        ],
      ),
      action: QuietAction(
        'Train something else',
        () => somethingElse(context, _date(data), todays: true),
        centred: true,
      ),
    );
  }

  Widget _rest(BuildContext context, _Data data, DayPlan day) {
    final date = _date(data);
    final missed = data.week.missed;
    final open = missed == null ? null : data.routines.byId[data.week.days[missed].routineId];
    final last = data.last;
    final yesterday = last != null && _daysBetween(dayOf(last.endedMs), data.today) == 1;
    return _Layout(
      bars: _bars(context, data),
      title: _title('Rest day'),
      about: [
        if (open != null)
          'You can still do ${weekdayNames[missed!]}’s workout: ${open.name}, about '
              '${routineMinutes(open, data.routines.exercises)} min.'
        else
          _nextWords(data) ?? 'Nothing to do today.',
      ],
      extra: _lines(context, data, day),
      rows: open != null
          ? _exercises(data, open)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (yesterday)
                  _Rows(
                    rows: [
                      ValueRow(
                        'Yesterday',
                        under: '${last.name}, ${timeBetween(last.startedMs, last.endedMs)}',
                        forward: true,
                        side: 0,
                        onTap: () => _open(PastWorkoutPage(id: last.id)),
                      ),
                    ],
                  ),
                ..._ahead(data),
              ],
            ),
      button: open == null ? null : BigButton('Do it today', () => openWorkout(context, routineId: open.id)),
      action: QuietAction(
        open == null ? 'Train today anyway' : 'Something else',
        () => somethingElse(context, date, todays: true),
        centred: true,
      ),
    );
  }

  Widget _running(BuildContext context, _Data data, Workout running) {
    var says = 'All sets are done.';
    for (final row in running.exercises) {
      final at = row.sets.indexWhere((s) => s.id == running.currentSet && s.doneAtMs == null);
      if (at < 0) continue;
      final set = setName(row.sets, at);
      final name = nameAmong(row.exercise, running.exercises.map((r) => r.exercise));
      says = set.isEmpty ? 'You are at $name.' : 'You are at ${set.toLowerCase()}, ${midway(name)}.';
    }
    if (running.exercises.isEmpty) says = 'No exercises yet.';
    // Left for hours, it says the day too.
    final day = live.workout == null || live.recent
        ? ''
        : '${relativeDay(dayOf(running.startedMs), dayOf(live.now()), inText: true)} ';
    final time = 'Started ${day}at ${timeOfDayText(running.startedMs)}.';
    return _Layout(
      bars: _bars(context, data),
      title: _title(running.name),
      about: ['$says $time'],
      rows: _Rows(
        rows: [
          for (final row in running.exercises)
            if (row.section == Section.workout)
              _ExerciseLine(
                listName(row.exercise),
                _sofar(row),
                _weight(row.exercise, row.sets.lastOrNull?.values.weightGrams),
                () => openExercise(context, row.exercise.id),
              ),
        ],
      ),
      button: BigButton('Keep training', () => openWorkout(context)),
      action: QuietAction('Finish', () => finishWorkout(context), centred: true),
      // A trainer's change waits until the workout is over.
      changes: false,
    );
  }

  /// "1 of 3 done", or how many sets there are while none is.
  static String _sofar(WorkoutExercise row) {
    final work = row.sets.where((s) => s.setType != SetType.warmUp);
    final done = work.where((s) => s.doneAtMs != null).length;
    if (done > 0) return '$done of ${work.length} done';
    final reps = {for (final set in work) set.values.reps};
    final each = reps.length == 1 && reps.single != null ? ' of ${reps.single}' : '';
    return '${plural(work.length, 'set')}$each';
  }

  Widget _noPlan(BuildContext context, _Data data) {
    final routines = data.routines.list;
    return _Layout(
      bars: _bars(context, data),
      title: _title('No plan yet'),
      about: const ['A plan tells you what to do on each day, and about how long it takes.'],
      extra: _coming(context, data),
      rows: _Rows(
        rows: [
          for (final routine in routines)
            ValueRow(
              routine.name,
              under: plural(routine.exercises.length, 'exercise'),
              forward: true,
              side: 0,
              onTap: () => _open(RoutinePage(routine.id)),
            ),
          if (routines.isEmpty) ...[
            ValueRow(
              'Make my own',
              under: 'Choose the days and the exercises',
              forward: true,
              side: 0,
              onTap: () => _open(const WeekPage(draft: ownPlan)),
            ),
            ValueRow(
              'A single workout',
              under: 'From 20 to 60 min, only today',
              forward: true,
              side: 0,
              onTap: () => _open(const SinglePage()),
            ),
          ] else
            ValueRow('Make a plan from these', forward: true, side: 0, onTap: _makeWeek),
        ],
      ),
      button: BigButton('Choose a plan', _pickAWeek),
      action: QuietAction('Train without a plan', () => openWorkout(context), centred: true),
    );
  }

  /// What else there is to say about today: another workout done, a changed date, changes to come.
  List<Widget> _lines(BuildContext context, _Data data, DayPlan day, {DoneWorkout? other}) {
    final dim = AppType.small.copyWith(color: context.colors.dim);
    return [
      if (other != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            'Done today: ${other.name}, ${plural(other.sets, 'set')}, '
            '${timeBetween(other.startedMs, other.endedMs)}.',
            style: dim,
          ),
        ),
      // Once its workout is done there is nothing to take back.
      if (day.changed && !day.plannedDone)
        _undoLine(context, 'Only this date is changed.', () => store.clearDate(date: day.date)),
      // The day shown has its own line above.
      ..._coming(context, data, except: day.changed ? day.date : null),
      if (data.week.week == null)
        Wrap(
          spacing: 32,
          children: [
            if (data.routines.list.isNotEmpty) QuietAction('Make a plan from these', _makeWeek),
            QuietAction('Choose a plan', _pickAWeek),
          ],
        ),
    ];
  }

  /// Every changed date still ahead, however far, each with a way back.
  List<Widget> _coming(BuildContext context, _Data data, {String? except}) => [
    for (final change in data.week.coming)
      if (change.date != except)
        _undoLine(
          context,
          '${fullDay(DateTime.parse(change.date), data.today)}: '
          '${data.routines.byId[change.routineId]?.name ?? 'Rest'}',
          () => store.clearDate(date: change.date),
        ),
  ];

  Widget _undoLine(BuildContext context, String says, Future<void> Function() undo) => Row(
    spacing: 16,
    children: [
      Expanded(
        child: Text(says, style: AppType.small.copyWith(color: context.colors.dim)),
      ),
      QuietAction('Undo', () => changeDates(context, undo)),
    ],
  );

  Widget _bars(BuildContext context, _Data data) {
    final todays = data.today.weekday - 1;
    final days = barDays(data.week);
    final filled = days.indexWhere((d) => d.day == todays);
    void week() => showWeek(context, (
      today: data.today,
      week: data.week,
      routines: data.routines.byId,
      running: data.running != null,
    ));
    final still = MediaQuery.disableAnimationsOf(context);
    return DayBars(
      barMarks(days, todays),
      from: weekStart(data.today),
      onTap: week,
      filling: still || filled < 0 ? null : (bar: filled, part: _fill),
    );
  }

  void _pickAWeek() {
    homeTab.value = HomeTab.plans.index;
  }

  Future<void> _makeWeek() async {
    Week? suggested;
    if (!await attempt(context, () async => suggested = await store.suggestWeek()) || !mounted) return;
    final days = suggested!.days;
    await _open(
      WeekPage(
        draft: Week(id: 0, name: ownPlan.name, days: days, active: false),
      ),
    );
  }

  /// The name of the day, rising into place the first time of a day.
  Widget _title(String name) => Rise(
    duration: _rises == true ? motion(context, 280) : Duration.zero,
    child: Headline(name, AppType.day, header: true),
  );
}

/// How many exercises a shorter day keeps, as the core's `SHORT`.
const _short = 4;

enum _Else { shorter, lighter, move, rest }

/// A part of the page that is read at this place, whatever stands above it.
Widget _read(double order, Widget child) =>
    Semantics(container: true, explicitChildNodes: true, sortKey: OrdinalSortKey(order), child: child);

/// The week, the day's name and a line about it, then the rows; at the foot the button and a quiet
/// word under it.
class _Layout extends StatelessWidget {
  const _Layout({
    required this.title,
    this.about = const [],
    this.bars,
    this.at,
    this.extra = const [],
    this.rows,
    this.after,
    this.button,
    this.action,
    this.second,
    this.changes = true,
  });

  /// Whether what a trainer changed is said here.
  final bool changes;
  final Widget title;
  final Widget? bars, rows, button, action, second;

  /// A line over the name, and lines under it.
  final String? at, after;
  final List<String> about;
  final List<Widget> extra;

  @override
  Widget build(BuildContext context) {
    final dim = context.colors.dim;
    final small = AppType.small.copyWith(color: dim);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          key: const ValueKey('body'),
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (bars case final bars?)
                  _read(6, Padding(padding: const EdgeInsets.fromLTRB(24, 10, 24, 0), child: bars)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 22),
                      // What a trainer changed stands above the day, and scrolls with it.
                      if (changes) const ChangeNotes(side: 0, below: 16),
                      if (changes) MeetNotes(today()),
                      _read(
                        1,
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (at case final at?)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Text(at, style: AppType.weight(600, 15).copyWith(color: dim)),
                              ),
                            title,
                            if (about.isNotEmpty) const SizedBox(height: 10),
                            for (final line in about) Text(line, style: AppType.say.copyWith(color: dim)),
                          ],
                        ),
                      ),
                      if (extra.isNotEmpty)
                        _read(2, Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: extra)),
                      // The buttons at the foot are read here.
                      Semantics(
                        // Kept as it is when what is around it changes: no two may stand for one foot.
                        key: const ValueKey('foot here'),
                        container: true,
                        explicitChildNodes: true,
                        sortKey: const OrdinalSortKey(3),
                        traversalParentIdentifier: context,
                        child: const SizedBox(height: 14),
                      ),
                      if (rows case final rows?) _read(5, rows),
                      if (after case final after?)
                        _read(
                          5,
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Text(after, style: small),
                          ),
                        ),
                      if (team?.attached ?? false)
                        _read(5, const Align(alignment: Alignment.centerLeft, child: TeamEntry(quiet: true))),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Semantics(
          key: const ValueKey('foot'),
          container: true,
          explicitChildNodes: true,
          traversalChildIdentifier: context,
          // The quiet words stand on the band, and the band on the tabs. Where the page scrolls under them, a
          // hairline says where it ends.
          child: Container(
            decoration: isBigText(context)
                ? BoxDecoration(
                    border: Border(top: BorderSide(color: context.colors.line)),
                  )
                : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (action != null || second != null)
                  // Read after the band, which is the first thing to do.
                  _read(
                    2,
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Wrap(alignment: WrapAlignment.center, spacing: 32, children: [?action, ?second]),
                    ),
                  ),
                if (button case final button?) _read(1, AtFoot(child: button)) else const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Rows with a hairline over each and one under the last. On a narrow phone only those that stand
/// whole above the button are shown, and the rest by number.
class _Rows extends StatefulWidget {
  const _Rows({required this.rows, this.total, this.onMore});
  final List<Widget> rows;

  /// How many there are, and what shows them all, where not every one is in [rows].
  final int? total;
  final VoidCallback? onMore;

  @override
  State<_Rows> createState() => _RowsState();
}

class _RowsState extends State<_Rows> {
  static const _moreHeight = 49.0;

  /// How many fit; null while that is not known or all do.
  int? _fit;

  /// Where not even one fits, what puts the first under the fold instead of half above it.
  double _gap = 0;
  Size? _screen;

  void _measure(_) {
    if (!mounted || _fit != null || _gap > 0) return;
    final column = context.findRenderObject();
    final scroll = Scrollable.maybeOf(context);
    if (column is! RenderFlex || scroll == null || !column.hasSize) return;
    final view = scroll.context.findRenderObject()! as RenderBox;
    var bottom = column.localToGlobal(Offset.zero, ancestor: view).dy + scroll.position.pixels;
    final heights = [for (final child in column.getChildrenAsList()) child.size.height];
    var whole = 0, withMore = 0;
    for (var i = 0; i < widget.rows.length; i++) {
      bottom += heights[i];
      if (bottom <= view.size.height) whole++;
      if (bottom + _moreHeight <= view.size.height) withMore++;
    }
    final all = whole == widget.rows.length && (widget.total ?? whole) == whole;
    final room = view.size.height - column.localToGlobal(Offset.zero, ancestor: view).dy - scroll.position.pixels;
    if (all) return;
    if (withMore > 0) {
      setState(() => _fit = withMore);
    } else if (room > 0 && whole == 0) {
      setState(() => _gap = room);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.rows.isEmpty) return const SizedBox.shrink();
    final screen = MediaQuery.sizeOf(context);
    if (screen != _screen) {
      _screen = screen;
      _fit = null;
      _gap = 0;
    }
    // With large words the page is scrolled anyway.
    final narrow = screen.width < 360 && !isBigText(context) && widget.onMore != null;
    if (narrow) WidgetsBinding.instance.addPostFrameCallback(_measure);
    final shown = narrow ? widget.rows.take(_fit ?? widget.rows.length).toList() : widget.rows;
    final left = (widget.total ?? widget.rows.length) - shown.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (narrow && _gap > 0) SizedBox(height: _gap),
        ...shown,
        Divider(height: 1, thickness: 1, color: context.colors.line),
        if (left > 0 && widget.onMore != null) _MoreRow('and $left more', widget.onMore!),
      ],
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.words);
  final String words;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Semantics(
      header: true,
      child: Text(words, style: AppType.small.copyWith(color: context.colors.dim)),
    ),
  );
}

/// What a workout together holds, as whoever asked made it. Without internet it is what the phone last
/// knew, or one line that says so.
class _MeetExercises extends StatefulWidget {
  const _MeetExercises(this.meet, this.onMore, {super.key});
  final Meet meet;
  final VoidCallback onMore;

  @override
  State<_MeetExercises> createState() => _MeetExercisesState();
}

class _MeetExercisesState extends State<_MeetExercises> {
  /// Each exercise: its id where it has a page, its name and "3 sets of 8". Null while asked for.
  List<(String?, String, String)>? _rows;
  var _asked = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    var file = widget.meet.plan;
    try {
      file ??= (await meets!.open(widget.meet)).plan;
      if (file != null) {
        final routine = TeamRoutine(file);
        final shipped = await exercisesById(routine.ids.where((id) => !routine.own.containsKey(id)));
        _rows = [
          for (final (i, id) in routine.ids.indexed)
            if (routine.parts[i] == Section.workout)
              (
                shipped.containsKey(id) ? id : null,
                routine.own[id]?.name ?? (shipped[id] == null ? 'An exercise' : listName(shipped[id]!)),
                [plural(routine.sets[i], 'set'), if (routine.reps[i].isNotEmpty) 'of ${routine.reps[i]}'].join(' '),
              ),
        ];
      }
    } on Object catch (e) {
      debugPrint('Not loaded: $e');
    }
    if (mounted) setState(() => _asked = true);
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    if (rows == null) {
      return _asked
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'The exercises did not load. They show here once you are connected to the internet.',
                style: AppType.small.copyWith(color: context.colors.dim),
              ),
            )
          : const SizedBox.shrink();
    }
    final shown = rows.length > 6 ? 5 : rows.length;
    return _Rows(
      rows: [
        for (final (id, name, asked) in rows.take(shown))
          _ExerciseLine(name, asked, '', id == null ? widget.onMore : () => openExercise(context, id)),
      ],
      total: rows.length,
      onMore: widget.onMore,
    );
  }
}

/// One exercise: its name, what is asked, and the weight it will be offered.
class _ExerciseLine extends StatelessWidget {
  const _ExerciseLine(this.name, this.asked, this.weight, this.onTap, {this.quiet = false});

  /// [asked] is "3 sets of 10".
  final String name, asked, weight;
  final VoidCallback onTap;

  /// Of a day that is not today.
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final small = AppType.small.copyWith(color: c.dim);
    // With large words, and on a narrow phone, the sets and the weight go under the name.
    final width = MediaQuery.sizeOf(context).width;
    final big = isBigText(context) || width < 360;
    final named = Text(name, style: quiet ? AppType.list.copyWith(color: c.dim) : AppType.list);
    final space = weight.indexOf(' ');
    final heavy = space < 0
        ? null
        : Text.rich(
            TextSpan(
              text: weight.substring(0, space),
              children: [
                TextSpan(
                  text: weight.substring(space),
                  style: AppType.small.copyWith(color: c.dim, fontVariations: const [FontVariation('wght', 500)]),
                ),
              ],
            ),
            style: quiet ? AppType.list.copyWith(color: c.dim) : AppType.weight(800, 18).copyWith(height: 24 / 18),
            textAlign: big ? TextAlign.start : TextAlign.end,
          );
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(vertical: 6),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.line)),
            ),
            child: big
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      named,
                      Wrap(
                        spacing: 16,
                        children: [
                          Text(asked, style: small),
                          ?heavy,
                        ],
                      ),
                    ],
                  )
                : Row(
                    children: [
                      Expanded(child: named),
                      const SizedBox(width: 12),
                      // A range or a time on each side is long: it takes a second line.
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: width * 0.34),
                        child: Text(asked, style: small, textAlign: TextAlign.end),
                      ),
                      ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 76),
                        child: Align(alignment: Alignment.centerRight, widthFactor: 1, child: heavy),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// "and 3 more", under the rows.
class _MoreRow extends StatelessWidget {
  const _MoreRow(this.words, this.onTap);
  final String words;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              Expanded(
                child: Text(words, style: AppType.small.copyWith(color: context.colors.dim)),
              ),
              Glyph(Glyphs.forward, size: 20, color: context.colors.planned),
            ],
          ),
        ),
      ),
    ),
  );
}
