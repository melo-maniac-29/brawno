import 'dart:async';

import 'package:fit_app/first/setup_page.dart';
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
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/scene.dart';
import 'package:fit_app/workout/routine_draft.dart';
import 'package:fit_app/ui/rows.dart';
import 'package:fit_app/ui/widgets.dart';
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

  /// What today's routine would offer, for each exercise of its workout part.
  List<int?> weights,
  bool lighter,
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
  /// The date and routine a lighter day was chosen for.
  (DateTime, int)? _lighter;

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
    final lighter = routine != null && _lighter == (now, routine.id);
    final weights = routine == null
        ? const <int?>[]
        : await store.offeredWeights(routineId: routine.id, lighter: lighter);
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
    );
  }

  Future<void> _open(Widget page) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) => Loader(
    of: (today(), _lighter),
    load: _load,
    // A running workout can be gone on with all the same.
    failed: (message, again) => ListenableBuilder(
      listenable: live,
      builder: (context, _) => _Layout(
        body: [
          _title('That did not load'),
          const SizedBox(height: 20),
          _read(2, Text('Your workouts are safe on this phone.', style: AppType.say)),
        ],
        button: live.workout == null
            ? BigButton('Try again', again)
            : BigButton('Keep training', () => openWorkout(context)),
        action: live.workout == null ? null : QuietAction('Try again', again),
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
    final date = daysFrom(weekStart(data.today), 7)[data.today.weekday - 1];
    final own = data.routines.byId[data.week.days[data.today.weekday - 1].routineId];
    return _Layout(
      bars: data.week.week == null ? null : _bars(context, data),
      body: [
        _title(meet.title),
        _read(
          2,
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Text(
              'At ${timeOfDayText(at)}${names.isEmpty ? '. Nobody else has said yes yet.' : ' with ${namesOf(names)}'}',
              style: AppType.say,
            ),
          ),
        ),
        if (meet.started(meets!.me, at) case final there when there.isNotEmpty)
          _read(
            2,
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('${namesOf(there)} ${there.length == 1 ? 'has' : 'have'} started', style: AppType.say),
            ),
          ),
      ],
      button: BigButton('Start together', () => startMeet(context, meet, at)),
      action: QuietAction('Who is coming', () => _open(MeetPage(meet.id))),
      entry: QuietAction(
        'Something else',
        () => own == null ? somethingElse(context, date, todays: true) : openWorkout(context, routineId: own.id),
      ),
    );
  }

  Widget _training(BuildContext context, _Data data, DayPlan day, Routine routine, DoneWorkout? other) {
    final exercises = data.routines.exercises;
    final dim = AppType.text.copyWith(color: context.colors.dim);
    final sentence = AppType.say.copyWith(fontSize: 18);
    final work = [
      for (final e in routine.exercises)
        if (e.section == Section.workout) e,
    ];
    final parts = _parts(routine);
    final first = data.last == null;
    final since = data.last == null ? 0 : _daysBetween(dayOf(data.last!.endedMs), data.today);
    final back = since >= _away;
    final sessionName = (name: routine.name, save: () async => routine.id);
    final date = daysFrom(weekStart(data.today), 7)[data.today.weekday - 1];
    return _Layout(
      bars: _bars(context, data),
      body: [
        _title(routine.name),
        _read(
          2,
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (first) ...[
                const SizedBox(height: 16),
                Text('Your first workout. We show you every step.', style: sentence),
                const SizedBox(height: 6),
              ] else if (back) ...[
                const SizedBox(height: 16),
                Text(
                  data.lighter
                      ? 'Lighter today: less weight, one set less.'
                      : 'Good to have you back. After ${awayWords(since)} start easy. '
                            'Strength comes back fast.',
                  style: sentence,
                ),
                const SizedBox(height: 4),
                QuietAction(
                  data.lighter ? 'Use my old weights' : 'Make today lighter',
                  () => setState(() => _lighter = data.lighter ? null : (data.today, routine.id)),
                ),
              ],
              if (first) ...[
                Text(parts, style: dim),
                Text('About ${routineMinutes(routine, exercises)} min', style: dim),
              ],
              ..._lines(context, data, day, other: other),
            ],
          ),
        ),
      ],
      list: first
          ? const []
          : [
              // As many as fit with the button; large text scrolls instead.
              for (final (i, entry) in work.indexed)
                if (exercises[entry.exerciseId] case final exercise? when i < _rows(context))
                  _ExerciseLine(
                    exercise.id,
                    listName(exercise),
                    workSummary(exercise, entry),
                    _weight(exercise, data.weights.elementAtOrNull(i)),
                    () => openExercise(context, exercise.id),
                  ),
              if (!back || work.length > _rows(context))
                InkWell(
                  onTap: () => _open(RoutinePage(routine.id)),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '$parts, about ${routineMinutes(routine, exercises)} min',
                        style: AppType.small.copyWith(color: context.colors.dim),
                      ),
                    ),
                  ),
                ),
              TeamEntry(routine: sessionName, quiet: true),
            ],
      listGap: back ? 12 : 24,
      button: BigButton('Start', () => openWorkout(context, routineId: routine.id, lighter: data.lighter)),
      action: first
          ? QuietAction('See the exercises', () => _open(RoutinePage(routine.id)))
          : QuietAction('Something else', () => somethingElse(context, date, todays: true)),
    );
  }

  static int _rows(BuildContext context) => isBigText(context)
      ? 1000
      : MediaQuery.sizeOf(context).height >= 800
      ? 3
      : 2;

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
    final dim = AppType.text.copyWith(color: context.colors.dim);
    final routine = next.routine;
    final date = daysFrom(weekStart(data.today), 14)[next.day + (next.thisWeek ? 0 : 7)];
    final tomorrow = DateTime(data.today.year, data.today.month, data.today.day + 1);
    return _Layout(
      bars: _bars(context, data),
      body: [
        _title(routine.name),
        const SizedBox(height: 20),
        _read(
          2,
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Your first workout is ${dateText(date) == dateText(tomorrow) ? 'tomorrow' : 'on ${weekdayNames[next.day]}'}.',
                style: AppType.say,
              ),
              const SizedBox(height: 6),
              Text('Or do it now instead. We show you every step.', style: AppType.text),
              const SizedBox(height: 14),
              Text(_parts(routine), style: dim),
              Text('About ${routineMinutes(routine, data.routines.exercises)} min', style: dim),
              ..._lines(context, data, day),
            ],
          ),
        ),
      ],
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
      action: QuietAction('See the exercises', () => _open(RoutinePage(routine.id))),
      entry: const TeamEntry(quiet: true),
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

  Widget _finished(BuildContext context, _Data data, DayPlan day, DoneWorkout done) {
    final date = daysFrom(weekStart(data.today), 7)[data.today.weekday - 1];
    return _Layout(
      sky: Time.done,
      bars: _bars(context, data),
      body: [
        _title('Done', style: AppType.word),
        _said(context, data, day, '${done.name}, ${timeBetween(done.startedMs, done.endedMs)}', _next(data)),
      ],
      action: QuietAction('Train something else', () => somethingElse(context, date, todays: true)),
      entry: const TeamEntry(quiet: true),
    );
  }

  Widget _rest(BuildContext context, _Data data, DayPlan day) {
    final date = daysFrom(weekStart(data.today), 7)[data.today.weekday - 1];
    final missed = data.week.missed;
    final open = missed == null ? null : data.routines.byId[data.week.days[missed].routineId];
    return _Layout(
      bars: _bars(context, data),
      body: [
        _title('Rest', style: AppType.word),
        if (open == null) ...[
          _said(context, data, day, 'Nothing to do today.', ''),
          _nextRow(data),
        ] else
          _said(
            context,
            data,
            day,
            'You can still do ${weekdayNames[missed!]}’s workout.',
            '${open.name}, ${routineMinutes(open, data.routines.exercises)} min',
          ),
      ],
      button: open == null
          ? null
          : BigButton('Do it today', () => openWorkout(context, routineId: open.id), kind: BigKind.second),
      action: QuietAction(
        open == null ? 'Train today' : 'Something else',
        () => somethingElse(context, date, todays: true),
      ),
      entry: const TeamEntry(quiet: true),
    );
  }

  Widget _running(BuildContext context, _Data data, Workout running) {
    final rows = running.exercises;
    var says = 'All sets done';
    for (final row in rows) {
      final at = row.sets.indexWhere((s) => s.id == running.currentSet && s.doneAtMs == null);
      if (at < 0) continue;
      final set = setName(row.sets, at);
      says = set.isEmpty ? row.exercise.name : '${row.exercise.name}, ${set.toLowerCase()}';
    }
    if (rows.isEmpty) says = 'No exercises yet';
    return _Layout(
      bars: data.week.week == null ? null : _bars(context, data),
      body: [
        _title(running.name),
        _said(
          context,
          data,
          null,
          says,
          // Left for hours, the time since it began says nothing.
          live.workout == null || live.recent
              ? '${timeBetween(running.startedMs, live.now())} so far'
              : 'Nothing since ${endedEarlier(live)}',
        ),
      ],
      button: BigButton('Keep training', () => openWorkout(context)),
      // Left a while ago: it may be over, and only needs saving.
      action: live.recent ? null : QuietAction('Finish', () => finishWorkout(context)),
      entry: const TeamEntry(quiet: true),
      // A trainer's change waits until the workout is over.
      changes: false,
    );
  }

  Widget _noPlan(BuildContext context, _Data data) {
    final routines = data.routines.list;
    final dim = AppType.small.copyWith(color: context.colors.dim);
    return _Layout(
      body: [
        _title('No plan yet'),
        _read(
          2,
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Choose one. Then you know what to do each day.', style: AppType.say),
              ..._coming(context, data),
              if (routines.isEmpty) ...[
                const SizedBox(height: 8),
                for (final (place, name, under, icon) in places)
                  Answer(name, under, icon: icon, side: 0, onTap: () => _open(DaysPage(SetupChoices()..place = place))),
              ],
            ],
          ),
        ),
      ],
      list: [
        for (final routine in routines)
          MergeSemantics(
            child: InkWell(
              onTap: () => _open(RoutinePage(routine.id)),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(routine.name, style: AppType.list),
                    Text(plural(routine.exercises.length, 'exercise'), style: dim),
                  ],
                ),
              ),
            ),
          ),
        if (routines.isNotEmpty) QuietAction('Make a plan from these', _makeWeek),
        const TeamEntry(quiet: true),
      ],
      button: BigButton('Choose a plan', _pickAWeek),
      action: QuietAction('Train without a plan', () => openWorkout(context)),
    );
  }

  /// A sentence, a second line about it, and what else there is to say about the day.
  Widget _said(BuildContext context, _Data data, DayPlan? day, String sentence, String line) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 20),
      _read(
        2,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(sentence, style: AppType.say),
            const SizedBox(height: 6),
            if (line.isNotEmpty) Text(line, style: AppType.text.copyWith(color: context.colors.dim)),
            if (day != null) ..._lines(context, data, day),
          ],
        ),
      ),
    ],
  );

  /// "Friday: Legs and glutes, 55 min", or empty when nothing is ahead.
  /// The next workout with its day and length, read as one sentence.
  Widget _nextRow(_Data data) {
    final next = nextWorkout(data.week, data.routines.byId, data.today.weekday - 1);
    if (next == null) return const SizedBox.shrink();
    final minutes = routineMinutes(next.routine, data.routines.exercises);
    final words = [
      Text(weekdayNames[next.day].substring(0, 3), style: AppType.weight(600, 17)),
      Text(next.routine.name, style: AppType.weight(600, 19).copyWith(height: 1.2)),
      Text('$minutes min', style: AppType.weight(600, 17)),
    ];
    return _read(
      2,
      Semantics(
        container: true,
        label: _next(data),
        excludeSemantics: true,
        child: Container(
          constraints: const BoxConstraints(minHeight: 78),
          alignment: Alignment.centerLeft,
          child: isBigText(context)
              ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: words)
              : Row(
                  spacing: 14,
                  children: [
                    words[0],
                    Expanded(child: words[1]),
                    words[2],
                  ],
                ),
        ),
      ),
    );
  }

  String _next(_Data data) {
    final next = nextWorkout(data.week, data.routines.byId, data.today.weekday - 1);
    if (next == null) return '';
    final minutes = routineMinutes(next.routine, data.routines.exercises);
    return '${weekdayNames[next.day]}: ${next.routine.name}, $minutes min';
  }

  /// What else there is to say about today: another workout done, a changed date, changes to come.
  List<Widget> _lines(BuildContext context, _Data data, DayPlan day, {DoneWorkout? other}) {
    final dim = AppType.text.copyWith(color: context.colors.dim);
    return [
      if (other != null) ...[
        const SizedBox(height: 14),
        Text(
          'Done today: ${other.name}, ${plural(other.sets, 'set')}, '
          '${timeBetween(other.startedMs, other.endedMs)}.',
          style: dim,
        ),
      ],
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
        child: Text(says, style: AppType.text.copyWith(color: context.colors.dim)),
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
    return Row(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 6, 0),
            child: Builder(
              builder: (context) => DayBars(
                barMarks(days, todays),
                sun: context.dependOnInheritedWidgetOfExactType<_Sun>()?.colour,
                onTap: week,
                filling: still || filled < 0 ? null : (bar: filled, part: _fill),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 8, right: 12),
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.4,
            child: QuietAction('Week', week, glyph: Glyphs.forward, small: true),
          ),
        ),
      ],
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
  Widget _title(String name, {TextStyle? style}) => _read(
    1,
    Rise(
      duration: _rises == true ? motion(context, 280) : Duration.zero,
      child: style != null
          ? Headline(name, style, header: true)
          : LayoutBuilder(
              builder: (context, room) => Headline(name, _named(context, name, room.maxWidth), header: true),
            ),
    ),
  );

  /// The large name of a day: smaller until it takes two lines.
  static TextStyle _named(BuildContext context, String name, double width) {
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2);
    final base = DefaultTextStyle.of(context).style.merge(AppType.question);
    var size = 48.0;
    while (size > 32) {
      final painter = TextPainter(
        text: TextSpan(
          text: name,
          style: base.copyWith(fontSize: size, letterSpacing: size * -0.035),
        ),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout(maxWidth: width);
      final lines = painter.computeLineMetrics().length;
      painter.dispose();
      if (lines <= 2) break;
      size -= 2;
    }
    return AppType.question.copyWith(fontSize: size, letterSpacing: size * -0.035);
  }
}

/// A part of the page that is read at this place, whatever stands above it.
Widget _read(double order, Widget child) =>
    Semantics(container: true, explicitChildNodes: true, sortKey: OrdinalSortKey(order), child: child);

/// The sky with the week and the day's name, what scrolls under it, and at the foot the button and
/// one quiet action.
class _Layout extends StatelessWidget {
  const _Layout({
    required this.body,
    this.sky = Time.day,
    this.bars,
    this.list = const [],
    this.listGap = 24,
    this.button,
    this.action,
    this.entry,
    this.changes = true,
  });

  final Time sky;

  /// Whether what a trainer changed is said here.
  final bool changes;
  final Widget? bars, button, action;

  /// The way into a team workout, where no list holds it.
  final Widget? entry;
  final List<Widget> body, list;
  final double listGap;

  /// Rows of exercises and routines go across; a quiet action is as wide as its words.
  static List<Widget> _wide(List<Widget> list) => [
    for (final item in list)
      switch (item) {
        _ExerciseLine() || MergeSemantics() => SizedBox(width: double.infinity, child: item),
        _ => item,
      },
  ];

  @override
  Widget build(BuildContext context) => _column(context, bars, body, list, listGap, button, action, entry, changes);

  Widget _column(
    BuildContext context,
    Widget? bars,
    List<Widget> body,
    List<Widget> list,
    double listGap,
    Widget? button,
    Widget? action,
    Widget? entry,
    bool changes,
  ) {
    // The scene gives way first where there is little height or the words are large.
    // With nothing to list the sky is the page: a high sun and more of the hills.
    final cramped = MediaQuery.sizeOf(context).height < 700 || isBigText(context);
    final space = cramped ? null : (list.isEmpty ? 190.0 : 80.0);
    // Under the words, so that none of them stands on a hill.
    final hills = cramped ? 36.0 : (list.isEmpty ? 120.0 : 48.0);
    final sun = Skies.of(context, sky).sun;
    return UnderStatusBar(
      Skies.of(context, sky).sky,
      child: _page(context, bars, body, list, listGap, button, action, entry, changes, space, hills, sun),
    );
  }

  Widget _page(
    BuildContext context,
    Widget? bars,
    List<Widget> body,
    List<Widget> list,
    double listGap,
    Widget? button,
    Widget? action,
    Widget? entry,
    bool changes,
    double? space,
    double hills,
    Color sun,
  ) {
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
                Scene(
                  sky,
                  space: space,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (bars case final bars?)
                        _read(6, _Sun(sun, bars))
                      else
                        SizedBox(height: space == null ? 20 : 80),
                      SizedBox(height: space ?? 0),
                      _read(
                        1,
                        Padding(
                          padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: body.take(1).toList(),
                          ),
                        ),
                      ),
                      SizedBox(height: hills),
                    ],
                  ),
                ),
                _read(
                  1,
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // What a trainer changed stands above the day, and scrolls with it.
                        if (changes) const ChangeNotes(side: 0, below: 16),
                        if (changes) MeetNotes(today()),
                        ...body.skip(1),
                        // The buttons at the foot are read here.
                        Semantics(
                          // Kept as it is when what is around it changes: no two may stand for one foot.
                          key: const ValueKey('foot here'),
                          container: true,
                          explicitChildNodes: true,
                          sortKey: const OrdinalSortKey(3),
                          traversalParentIdentifier: context,
                          child: SizedBox(height: list.isEmpty ? 1 : listGap),
                        ),
                        if (list.isNotEmpty)
                          _read(5, Column(crossAxisAlignment: CrossAxisAlignment.start, children: _wide(list))),
                        if (entry != null) _read(5, Align(alignment: Alignment.centerLeft, child: entry)),
                      ],
                    ),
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
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, button == null && action == null ? 0 : 12, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ?button,
                if (action != null) Center(child: action),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The colour of a day done, handed to the week on a sky.
class _Sun extends InheritedWidget {
  const _Sun(this.colour, Widget child) : super(child: child);
  final Color colour;

  @override
  bool updateShouldNotify(_Sun old) => old.colour != colour;
}

/// An exercise of today with its picture and the weight it will be offered.
class _ExerciseLine extends StatelessWidget {
  const _ExerciseLine(this.id, this.name, this.asked, this.weight, this.onTap);

  /// [asked] is "3 sets of 10".
  final String id, name, asked, weight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => PictureRow(
    name,
    picture: IgnorePointer(child: ExerciseImage(id, height: PictureRow.round)),
    under: asked,
    value: weight.isEmpty ? null : weight,
    onTap: onTap,
  );
}
