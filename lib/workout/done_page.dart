import 'dart:math';

import 'package:fit_app/meet/again.dart';
import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/progress/backup_ask.dart';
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
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/week/week.dart';
import 'package:fit_app/workout/note_sheet.dart';
import 'package:fit_app/workout/questions.dart';
import 'package:fit_app/workout/set_words.dart';
import 'package:fit_app/you/past_workout_page.dart';
import 'package:flutter/services.dart';
import 'package:fit_app/you/training_alert.dart';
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
  List<({Exercise exercise, StepUp step})> tries,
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
  // The same as last time says nothing.
  return more == 0 ? null : '$more more ${more == 1 ? 'set' : 'sets'} than $when.';
}

/// "22.5 kg", never parted.
String doneWeight(int grams) {
  final pounds = settings.value.pounds;
  return '${formatWeight(grams, pounds: pounds)}\u00a0${weightUnit(pounds: pounds)}';
}

/// "2 sets, 22.5 kg": what was done of one exercise, and the heaviest of it.
String doneSaid(Exercise exercise, List<WorkoutSet> done) {
  final weight = fieldsFor(exercise).contains(Field.weight)
      ? done.map((s) => s.values.weightGrams).nonNulls.fold(0, max)
      : 0;
  final pounds = settings.value.pounds;
  return [
    plural(done.length, 'set'),
    if (weight > 0) '${formatWeight(weight, pounds: pounds)} ${weightUnit(pounds: pounds)}',
  ].join(', ');
}

/// A name, and what is said of it at the right or, where that does not fit, under it. Opens the
/// exercise where [id] is given.
class DoneLine extends StatelessWidget {
  const DoneLine(this.name, this.said, {super.key, required this.line, required this.label, this.id});
  final String name, said, label;

  /// A hairline over it.
  final bool line;
  final String? id;

  @override
  Widget build(BuildContext context) {
    final open = id == null ? null : () => openExercise(context, id!);
    return Semantics(
      container: true,
      button: open != null,
      excludeSemantics: true,
      label: label,
      onTap: open,
      child: InkWell(
        onTap: open,
        child: Container(
          width: double.infinity,
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: line
              ? BoxDecoration(
                  border: Border(top: BorderSide(color: context.colors.line)),
                )
              : null,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            children: [
              Text(name, style: AppType.list),
              Text(said, style: AppType.small.copyWith(color: context.colors.dim)),
            ],
          ),
        ),
      ),
    );
  }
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
    // Where every time asked for was done, more weight next time. Two at most.
    final tries = <({Exercise exercise, StepUp step})>[];
    for (final row in workout.exercises) {
      if (!counts || tries.length == 2) break;
      if (row.section != Section.workout || !row.sets.any((s) => s.doneAtMs != null)) continue;
      if (tries.any((t) => t.exercise.id == row.exercise.id)) continue;
      final step = await store.nextStep(exerciseId: row.exercise.id);
      if (step != null) tries.add((exercise: row.exercise, step: step));
    }
    return (
      tries: tries,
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

  /// What else can be done with the workout just saved. [week] is its week, if that is whole now.
  Future<void> _more(Workout workout, {DateTime? week}) async {
    final what = await choose<VoidCallback>(context, 'More', [
      (workout.notes.isEmpty ? 'Add a note' : 'Change the note', () => _note(workout)),
      ('Fix a mistake', _correct),
      if (week != null) ('Share your week', () => openShare(context, () => sharedWeek(week))),
      if (_team?.keepOffer?.workout == widget.id) ('Save this workout', _keep),
    ]);
    if (mounted) what?.call();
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

  /// The one ink band of the orange room.
  Widget get _closing => AtFoot(child: BigButton('Close', _close, glyph: null));

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      bottom: false,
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
  );

  Widget _body(BuildContext context, _Data data) {
    _arrive();
    final c = context.colors;
    final dim = AppType.say.copyWith(color: c.dim);
    final small = AppType.small.copyWith(color: c.dim);
    final (:workout, :week, :routines, counts: counted, :first, :last, :going, :tries) = data;
    final started = dayOf(workout.startedMs);
    final day = started.weekday - 1;
    final work = [
      for (final e in workout.exercises)
        if (e.section == Section.workout)
          (exercise: e.exercise, done: [...e.sets.where((s) => s.doneAtMs != null && s.setType != SetType.warmUp)]),
    ];
    final sets = work.fold(0, (sum, e) => sum + e.done.length);
    final minutes = max(1, ((workout.endedMs ?? workout.startedMs) - workout.startedMs) ~/ 60000);
    final long = minutes < 60 ? '$minutes min' : '${minutes ~/ 60} h ${minutes % 60} min';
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
    final more = counted && last != null ? sinceLast(last, workout.startedMs) : null;
    // Once a week, on its first workout, and from four weeks on; with a plan or without.
    final weeks = counted && going.weeks.length >= 4 && going.weeks.last == 1 ? '${weeksOfText(going)}.' : null;
    final inWeek = planned && bars.isNotEmpty;
    Widget across(Widget child, {double top = 0}) =>
        Padding(padding: EdgeInsets.fromLTRB(24, top, 24, 0), child: child);
    // Large already, so it grows less with the phone's text size.
    Widget line(String words, {String? says, double top = 0}) => across(
      MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: Text(
          words,
          semanticsLabel: says,
          style: AppType.weight(700, 22).copyWith(height: 28 / 22),
        ),
      ),
      top: top,
    );
    // A part of the page, a hairline over it.
    Widget part(List<Widget> children) => Container(
      margin: const EdgeInsets.fromLTRB(24, 20, 24, 0),
      padding: const EdgeInsets.only(top: 14),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.line, width: 2)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
    // Without a new best, where the most was done.
    final most = records.isNotEmpty
        ? const <({Exercise exercise, List<WorkoutSet> done})>[]
        // All of them, in the order they were done: the page scrolls.
        : work.where((e) => e.done.isNotEmpty);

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
          // The one word of the room, as large as the page.
          child: Headline('Done.', AppType.figure(128).copyWith(height: 0.84)),
        ),
        top: 4,
      ),
    );
    final content = <Widget>[
      PageAction(
        QuietAction(
          'Share',
          () => openShare(context, () => sharedWorkout(widget.id), company: () => companyOf(widget.id)),
          says: 'Share a picture',
          glyph: Glyphs.share,
        ),
      ),
      heading,
      // What it was, in a few short lines, each read by itself.
      line('${workout.name}.', top: 18),
      line('${weekdayNames[day]}, $long.', says: '${weekdayNames[day]}, ${_spoken(long)}'),
      if (first) line('That was the first one.'),
      if (!counted) line('Only the warm-up this time. It is saved.'),
      if (sets > 0) line(['${plural(sets, 'set')}.', ?more].join(' ')),
      if (_team?.unsent case final unsent?) across(Text(unsent, style: dim), top: 12),
      if (records.isNotEmpty)
        part([
          Semantics(header: true, child: Text('New today', style: AppType.part)),
          const SizedBox(height: 6),
          for (final (i, one) in records.take(3).indexed)
            _best(one.exercise, one.set, widget.before[one.exercise.id] ?? const [], line: i > 0),
          if (records.length > 3) Text('and ${records.length - 3} more', style: small),
        ])
      else if (most.isNotEmpty)
        part([for (final (i, one) in most.indexed) _most(one.exercise, one.done, line: i > 0)]),
      if (weeks != null && !inWeek) across(Text(weeks, style: dim), top: 12),
      if (inWeek)
        part([
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            children: [
              Semantics(header: true, child: Text('This week', style: AppType.part)),
              if (due.isNotEmpty) Text('${due.where(trained).length} of ${due.length} done', style: small),
            ],
          ),
          const SizedBox(height: 14),
          DayBars(
            // The day of this workout is the square.
            barMarks(bars, day),
            onTap: null,
            from: weekStart(started),
            filling: filling < 0 ? null : (bar: filling, part: _fill),
          ),
          if (whole) ...[const SizedBox(height: 10), Text('That is your whole week.', style: small)],
          if (weeks != null) ...[const SizedBox(height: 10), Text(weeks, style: small)],
          if (next != null) ...[
            const SizedBox(height: 10),
            Semantics(
              container: true,
              child: Text(
                next.day == day && open != null
                    ? 'Still to do today: ${next.routine.name}.'
                    : 'Next: ${next.routine.name}, on ${weekdayNames[next.day]}.',
                style: small,
              ),
            ),
          ],
        ]),
      if (tries.isNotEmpty)
        part([
          Text('Next time, try', style: small),
          const SizedBox(height: 2),
          for (final one in tries) _try(context, one.exercise, one.step),
        ]),
      Companions(widget.id, padding: const EdgeInsets.fromLTRB(24, 24, 24, 0)),
      AgainTogether(widget.id),
      if (workout.notes.isNotEmpty) across(Text('“${workout.notes}”', style: AppType.say), top: 24),
      // One quiet word under the result: the rest is behind it, so that nothing reads as homework.
      across(QuietAction('More', () => _more(workout, week: whole ? started : null)), top: 16),
      OwnPlanNote(widget.id),
      BackupAsk(widget.id),
      TrainingAsk(widget.id),
      const SizedBox(height: 16),
    ];

    // The band stays at the bottom; on a small phone or with large words it ends the page instead.
    return Footed(foot: BigButton('Close', _close, glyph: null), children: content);
  }

  /// A new best, in a few words: "47.5 kg, your heaviest yet".
  Widget _best(Exercise exercise, WorkoutSet set, List<ExerciseRecord> before, {required bool line}) {
    final value = bestText(exercise, set, before).split(', before ').first;
    final said = switch (set.records.first) {
      RecordKind.heaviestWeight => '$value, your heaviest yet',
      RecordKind.mostReps => '$value, your most yet',
      RecordKind.longestDuration => '${value.replaceFirst('Longest, ', '')}, your longest yet',
      RecordKind.longestDistance => '${value.replaceFirst('Furthest, ', '')}, your furthest yet',
      RecordKind.leastAssistance => '$value, your least yet',
      // Weight and times together: said as the set that was done, without a sum of the two.
      RecordKind.oneRepMax || RecordKind.setVolume =>
        '${doneWeight(set.values.weightGrams ?? 0)}, ${set.values.reps}\u00a0times, your best yet',
    };
    return DoneLine(
      listName(exercise),
      said,
      line: line,
      label: '${listName(exercise)}, ${_spoken(said)}',
      id: exercise.id,
    );
  }

  Widget _most(Exercise exercise, List<WorkoutSet> done, {required bool line}) {
    final said = doneSaid(exercise, done);
    return DoneLine(
      listName(exercise),
      said,
      line: line,
      label: '${listName(exercise)}, ${_spoken(said)}',
      id: exercise.id,
    );
  }

  Widget _try(BuildContext context, Exercise exercise, StepUp step) {
    final pounds = settings.value.pounds;
    final grams = nextGrams(step);
    final weight = '${formatWeight(grams, pounds: pounds)} ${weightUnit(pounds: pounds)}';
    final shown = switch (exercise.kind) {
      Kind.bodyweightAssisted => '$weight of help',
      Kind.bodyweightAdded => '$weight extra',
      _ => weight,
    };
    return Text.rich(
      TextSpan(
        text: '${listName(exercise)} with $shown.',
        style: AppType.list,
        children: [
          TextSpan(
            text: ' ${reachedWords(exercise, [for (final n in step.lastReps) n.toInt()])}',
            style: AppType.say.copyWith(color: context.colors.dim),
          ),
        ],
      ),
    );
  }
}
