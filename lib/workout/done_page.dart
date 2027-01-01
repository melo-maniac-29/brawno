import 'dart:math';

import 'package:fit_app/meet/again.dart';
import 'package:fit_app/app.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/progress/going.dart';
import 'package:fit_app/progress/records.dart';
import 'package:fit_app/progress/series.dart' show daysBetween;
import 'package:fit_app/share/load.dart';
import 'package:fit_app/share/share_page.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/team/beside.dart';
import 'package:fit_app/team/company.dart';
import 'package:fit_app/team/session.dart';
import 'package:fit_app/library/how.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/rows.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/ui/scene.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/week/week.dart';
import 'package:fit_app/workout/note_sheet.dart';
import 'package:fit_app/you/past_workout_page.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// [counts] is false where only the warm-up or a stretch was done, as in You.
typedef _Data = ({
  Workout workout,
  WeekOverview week,
  Routines routines,
  bool counts,
  bool first,
  LastSame? last,
  Going going,
});

/// "47.5 kg" and "1 h 5 min" as they are said aloud.
String _spoken(String text) => text
    .replaceAll(RegExp(r'\bkg\b'), 'kilograms')
    .replaceAll(RegExp(r'\blb\b'), 'pounds')
    .replaceAll(RegExp(r'\b1 min\b'), '1 minute')
    .replaceAll(RegExp(r'\bmin\b'), 'minutes')
    .replaceAll(RegExp(r'\b1 h\b'), '1 hour')
    .replaceAll(RegExp(r'\bh\b'), 'hours');

/// "2 more sets than last Tuesday.", of the same workout the time before. Null with fewer now: what
/// is less is not compared.
String? sinceLast(LastSame last, int startedMs) {
  final more = last.setsNow - last.sets;
  if (more < 0 || last.sets == 0) return null;
  final then = dayOf(last.startedMs);
  final ago = daysBetween(last.startedMs, startedMs);
  final when = switch (ago) {
    0 => 'earlier the same day',
    1 => 'the day before',
    <= 7 => 'last ${weekdayNames[then.weekday - 1]}',
    _ => 'on ${then.day} ${monthName(then, dayOf(startedMs))}',
  };
  return more == 0 ? 'The same number of sets as $when.' : '$more more ${more == 1 ? 'set' : 'sets'} than $when.';
}

/// What the workout just saved added: the week filling up, what was done and what comes next.
class DonePage extends StatefulWidget {
  const DonePage(this.id, {super.key, required this.before});
  final int id;

  /// The bests of each exercise with a new one, as they were before this workout.
  final Map<String, List<ExerciseRecord>> before;

  @override
  State<DonePage> createState() => _DonePageState();
}

class _DonePageState extends State<DonePage> with SingleTickerProviderStateMixin {
  /// "Done" rises, then the day's bar fills.
  static const _rise = 280, _fillTime = 400;

  late final _moved = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: _rise + _fillTime),
  );
  late final _fill = CurvedAnimation(parent: _moved, curve: const Interval(_rise / (_rise + _fillTime), 1));

  /// Held, as the team may be gone before the page is.
  final _team = team;
  var _arrived = false;

  @override
  void dispose() {
    _team?.dropOffer(widget.id);
    _fill.dispose();
    _moved.dispose();
    super.dispose();
  }

  Future<_Data> _load() async {
    final workout = await store.workout(id: widget.id);
    // A day is done by the workouts that started on it.
    final week = await viewOverview(dayOf(workout.startedMs));
    final counted = [
      for (final w in await store.workouts(limit: 1000000))
        if (w.counts) w.id,
    ];
    final counts = counted.contains(widget.id);
    return (
      workout: workout,
      week: week,
      routines: await routinesWith(week.routines),
      counts: counts,
      first: counts && counted.length == 1,
      last: await store.sameAsLast(id: widget.id),
      going: await loadGoing(dayOf(workout.startedMs)),
    );
  }

  /// Moves once, and is felt once when it is all there.
  void _arrive() {
    if (_arrived) return;
    _arrived = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _moved.value = 1;
      HapticFeedback.mediumImpact();
    } else {
      _moved.forward().then((_) => HapticFeedback.mediumImpact());
    }
  }

  Future<void> _close() async {
    if (ModalRoute.of(context)!.isCurrent) await goHome(Navigator.of(context));
  }

  Future<void> _note(Workout workout) async {
    final note = (await showNoteSheet(context, workout.notes))?.text;
    if (note == null || !mounted) return;
    final edited = Workout(
      id: workout.id,
      name: workout.name,
      startedMs: workout.startedMs,
      endedMs: workout.endedMs,
      notes: note.trim(),
      exercises: workout.exercises,
    );
    if (await attempt(context, () => store.editWorkout(workout: edited))) dataChanged.value++;
  }

  /// The workout as it stands in the history. Deleted there, there is nothing left to show here.
  Future<void> _correct() async {
    if (!ModalRoute.of(context)!.isCurrent) return;
    final navigator = Navigator.of(context);
    await navigator.push(MaterialPageRoute<void>(builder: (_) => PastWorkoutPage(id: widget.id)));
    if (!mounted) return;
    try {
      if ((await store.workouts(limit: 1000000)).any((w) => w.id == widget.id)) return;
    } on Object {
      return;
    }
    if (mounted) navigator.pop();
  }

  Future<void> _keep() async {
    final messenger = ScaffoldMessenger.of(context);
    if (await attempt(context, _team!.keepOffered)) showNote(messenger, 'Saved in Plans, Your workouts.');
  }

  Widget get _closing => Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 4), child: BigButton('Close', _close));

  @override
  Widget build(BuildContext context) => Scaffold(
    body: UnderStatusBar(
      Skies.of(context, Time.done).sky,
      child: SafeArea(
        child: Loader(
          load: _load,
          // The way out is there also where the workout cannot be read.
          failed: (message, again) => Column(
            children: [
              Expanded(child: ErrorNote(message, again)),
              _closing,
            ],
          ),
          builder: (context, data) => ListenableBuilder(
            listenable: _team ?? const AlwaysStoppedAnimation(0),
            builder: (context, _) => _body(context, data),
          ),
        ),
      ),
    ),
  );

  Widget _body(BuildContext context, _Data data) {
    _arrive();
    final c = context.colors;
    final dim = AppType.text.copyWith(color: c.dim);
    final (:workout, :week, :routines, counts: counted, :first, :last, :going) = data;
    final day = dayOf(workout.startedMs).weekday - 1;
    final work = [
      for (final e in workout.exercises)
        if (e.section == Section.workout)
          (exercise: e.exercise, done: [...e.sets.where((s) => s.doneAtMs != null && s.setType != SetType.warmUp)]),
    ];
    final sets = work.fold(0, (sum, e) => sum + e.done.length);
    final minutes = max(1, ((workout.endedMs ?? workout.startedMs) - workout.startedMs) ~/ 60000);
    final planned = week.week != null;
    bool trained(DayPlan d) => d.doneWorkout != null || d.madeUp;
    final due = week.days.where((d) => d.routineId != null);
    final whole = planned && due.isNotEmpty && due.every(trained);
    final records = newRecords(workout);
    // Today's own workout still to do comes first, as after a warm-up alone.
    final open = trained(week.days[day]) ? null : routines.byId[week.days[day].routineId];
    final next = !planned
        ? null
        : open != null
        ? (day: day, routine: open, thisWeek: true)
        : nextWorkout(week, routines.byId, day);
    final bars = barDays(week);
    final filling = bars.indexWhere((d) => d.day == day && (d.doneWorkout != null || d.madeUp));
    Widget across(Widget child, {double top = 0}) =>
        Padding(padding: EdgeInsets.fromLTRB(24, top, 24, 0), child: child);

    // Nothing that is none is said.
    final counts = [
      (minutes, minutes == 1 ? 'minute' : 'minutes'),
      if (sets > 0) (sets, sets == 1 ? 'set' : 'sets'),
      if (records.isNotEmpty) (records.length, records.length == 1 ? 'new best' : 'new bests'),
    ];
    // Without a new best, where the most was done.
    final most = records.isNotEmpty
        ? const <({Exercise exercise, List<WorkoutSet> done})>[]
        : (work.where((e) => e.done.isNotEmpty).toList()..sort((a, b) => b.done.length - a.done.length)).take(2);

    // Read as one heading.
    final heading = Semantics(
      container: true,
      header: true,
      excludeSemantics: true,
      label: 'Done, ${workout.name}',
      child: across(
        AnimatedBuilder(
          animation: _moved,
          builder: (context, child) {
            final up = Curves.easeOut.transform((_moved.value * (_rise + _fillTime) / _rise).clamp(0, 1));
            return Transform.translate(offset: Offset(0, 12 * (1 - up)), child: child);
          },
          child: Headline('Done.', AppType.day),
        ),
        top: 24,
      ),
    );
    final actions = Wrap(
      alignment: WrapAlignment.center,
      spacing: 32,
      children: [
        QuietAction(workout.notes.isEmpty ? 'Add a note' : 'Change the note', () => _note(workout)),
        QuietAction('Fix a mistake', _correct),
        QuietAction(
          'Share a picture',
          () => openShare(context, () => sharedWorkout(widget.id), company: () => companyOf(widget.id)),
        ),
        if (whole) QuietAction('Share your week', () => openShare(context, () => sharedWeek(dayOf(workout.startedMs)))),
        if (_team?.keepOffer?.workout == widget.id) QuietAction('Save this workout', _keep),
      ],
    );
    // With large words or little height they scroll, or little else would be seen.
    final small = isBigText(context) || MediaQuery.sizeOf(context).height < 700;
    final sun = Skies.of(context, Time.done).sun;
    final space = MediaQuery.sizeOf(context).height < 700 || isBigText(context) ? null : 140.0;
    final content = <Widget>[
      Scene(
        Time.done,
        space: space,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The bars stand at the top and are read last.
            if (planned && bars.isNotEmpty)
              Semantics(
                container: true,
                traversalChildIdentifier: context,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: DayBars(
                    barMarks(bars, -1),
                    onTap: null,
                    sun: sun,
                    filling: filling < 0 ? null : (bar: filling, part: _fill),
                  ),
                ),
              ),
            SizedBox(height: space ?? 0),
            heading,
            SizedBox(height: space == null ? 40 : 90),
          ],
        ),
      ),
      if (first) across(Text('That was the first one.', style: AppType.say), top: 8),
      if (!counted) across(Text('Only the warm-up this time. It is saved.', style: AppType.say), top: 8),
      across(
        Wrap(spacing: 40, runSpacing: 12, children: [for (final (number, what) in counts) _count(number, what, dim)]),
        top: 8,
      ),
      if (counted && last != null)
        if (sinceLast(last, workout.startedMs) case final said?) across(Text(said, style: AppType.say), top: 14),
      if (whole) across(Text('That is your whole week.', style: dim), top: 14),
      // Once a week, on its first workout, and from four weeks on.
      if (counted && going.weeks.length >= 4 && going.weeks.last == 1)
        across(Text('That is ${weeksOfText(going)}.', style: dim), top: 14),
      if (_team?.unsent case final unsent?) across(Text(unsent, style: dim), top: 14),
      const SizedBox(height: 12),
      for (final one in records) across(_best(one.exercise, one.set, widget.before[one.exercise.id] ?? const [])),
      for (final one in most) across(_most(one.exercise, one.done)),
      Companions(widget.id, padding: const EdgeInsets.fromLTRB(24, 22, 24, 0)),
      AgainTogether(widget.id),
      if (next != null)
        across(
          Text(
            next.day == day && open != null
                ? 'Still to do today: ${next.routine.name}.'
                : 'Next is ${next.routine.name}, on ${weekdayNames[next.day]}.',
            style: dim,
          ),
          top: 14,
        ),
      if (workout.notes.isNotEmpty) across(Text('“${workout.notes}”', style: AppType.text), top: 18),
      if (small) across(actions, top: 14),
      const SizedBox(height: 16),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Semantics(
            container: true,
            explicitChildNodes: true,
            sortKey: const OrdinalSortKey(1),
            child: ListView(padding: EdgeInsets.zero, children: content),
          ),
        ),
        Semantics(
          container: true,
          explicitChildNodes: true,
          sortKey: const OrdinalSortKey(2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _closing,
              if (!small) Padding(padding: const EdgeInsets.symmetric(horizontal: 24), child: actions),
            ],
          ),
        ),
        // The week is read here, after all else.
        if (planned && bars.isNotEmpty)
          Semantics(
            container: true,
            explicitChildNodes: true,
            sortKey: const OrdinalSortKey(3),
            traversalParentIdentifier: context,
            child: const SizedBox(height: 1),
          ),
      ],
    );
  }

  /// A large number with what it counts.
  Widget _count(int number, String what, TextStyle dim) => Semantics(
    container: true,
    excludeSemantics: true,
    label: '$number $what',
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Large already: larger words would push the rest off the page.
        Text(
          '$number',
          textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
          style: AppType.number(1).copyWith(fontSize: 50, letterSpacing: -2.5, height: 1.05),
        ),
        Text(what, textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.5), style: dim),
      ],
    ),
  );

  Widget _picture(Exercise e) => ExerciseImage(pictureId(e), height: 50);

  /// A new best: the weight at the right where that says it, else the whole of it under the name.
  Widget _best(Exercise exercise, WorkoutSet set, List<ExerciseRecord> before) {
    final said = bestText(exercise, set, before);
    final parts = said.split(', before ');
    final weighed = const [RecordKind.heaviestWeight, RecordKind.leastAssistance].contains(set.records.first);
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: '${listName(exercise)}, ${_spoken(said)}',
      child: PictureRow(
        listName(exercise),
        picture: _picture(exercise),
        under: !weighed
            ? said
            : parts.length > 1
            ? 'Your best, before ${parts[1]}'
            : 'Your best yet',
        value: weighed ? parts.first : null,
      ),
    );
  }

  Widget _most(Exercise exercise, List<WorkoutSet> done) {
    final weight = fieldsFor(exercise).contains(Field.weight)
        ? done.map((s) => s.values.weightGrams).nonNulls.fold(0, max)
        : 0;
    final pounds = settings.value.pounds;
    return PictureRow(
      listName(exercise),
      picture: _picture(exercise),
      under: plural(done.length, 'set'),
      value: weight == 0 ? null : '${formatWeight(weight, pounds: pounds)} ${weightUnit(pounds: pounds)}',
    );
  }
}
