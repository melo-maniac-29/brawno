import 'package:fit_app/meet/again.dart';
import 'package:fit_app/app.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/progress/records.dart';
import 'package:fit_app/share/load.dart';
import 'package:fit_app/share/share_page.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/team/beside.dart';
import 'package:fit_app/team/company.dart';
import 'package:fit_app/team/session.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/scene.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/week/week.dart';
import 'package:fit_app/workout/note_sheet.dart';
import 'package:fit_app/you/past_workout_page.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

typedef _Data = ({Workout workout, WeekOverview week, Routines routines});

/// "47.5 kg" and "1 h 5 min" as they are said aloud.
String _spoken(String text) => text
    .replaceAll(RegExp(r'\bkg\b'), 'kilograms')
    .replaceAll(RegExp(r'\blb\b'), 'pounds')
    .replaceAll(RegExp(r'\b1 min\b'), '1 minute')
    .replaceAll(RegExp(r'\bmin\b'), 'minutes')
    .replaceAll(RegExp(r'\b1 h\b'), '1 hour')
    .replaceAll(RegExp(r'\bh\b'), 'hours');

/// A number stays on the line of its "h" or "min".
String _unbroken(String text) => text.replaceAll(RegExp(r'(?<=\d) (?=(h|min)\b)'), '\u00a0');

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
    return (workout: workout, week: week, routines: await routinesWith(week.routines));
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

  @override
  Widget build(BuildContext context) => Scaffold(
    body: UnderStatusBar(
      Skies.of(context, Time.done).sky,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Loader(
                load: _load,
                builder: (context, data) => ListenableBuilder(
                  listenable: _team ?? const AlwaysStoppedAnimation(0),
                  builder: (context, _) => _body(context, data),
                ),
              ),
            ),
            Semantics(
              container: true,
              sortKey: const OrdinalSortKey(2),
              child: Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 12), child: BigButton('Close', _close)),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _body(BuildContext context, _Data data) {
    _arrive();
    final c = context.colors;
    final dim = AppType.text.copyWith(color: c.dim);
    final head = AppType.weight(600, 17);
    final (:workout, :week, :routines) = data;
    final day = dayOf(workout.startedMs).weekday - 1;
    final sets = [
      for (final e in workout.exercises)
        if (e.section == Section.workout) ...e.sets,
    ].where((s) => s.doneAtMs != null).length;
    final time = timeBetween(workout.startedMs, workout.endedMs ?? workout.startedMs);
    final planned = week.week != null;
    bool trained(DayPlan d) => d.doneWorkout != null || d.madeUp;
    final due = week.days.where((d) => d.routineId != null);
    final whole = planned && due.isNotEmpty && due.every(trained);
    const all = 'That is your whole week.';
    final counted = [if (sets > 0) plural(sets, 'set'), if (whole) all];
    final line = counted.length == 2 ? '${counted.first}. $all' : counted.firstOrNull;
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

    final heading = <Widget>[
      // Read as one heading.
      Semantics(
        container: true,
        header: true,
        excludeSemantics: true,
        label: _spoken(['Done', workout.name, time, if (sets > 0) plural(sets, 'set')].join(', ')),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            across(
              AnimatedBuilder(
                animation: _moved,
                builder: (context, child) {
                  final up = Curves.easeOut.transform((_moved.value * (_rise + _fillTime) / _rise).clamp(0, 1));
                  return Transform.translate(offset: Offset(0, 12 * (1 - up)), child: child);
                },
                child: Headline('Done', AppType.word),
              ),
              top: 24,
            ),
            across(Text('${workout.name}, ${_unbroken(time)}', style: AppType.say), top: 20),
          ],
        ),
      ),
    ];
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
            ...heading,
            SizedBox(height: space == null ? 40 : 90),
          ],
        ),
      ),
      if (line != null)
        across(
          Semantics(
            container: true,
            excludeSemantics: true,
            // The count is in the heading already.
            label: whole ? all : null,
            child: Text(line, style: dim),
          ),
          top: 6,
        ),
      if (_team?.unsent case final unsent?) across(Text(unsent, style: dim), top: 6),
      if (records.isNotEmpty) ...[
        across(Semantics(header: true, child: Text('Your best so far', style: head)), top: 26),
        for (final one in records)
          across(
            _best(one.exercise, bestText(one.exercise, one.set, widget.before[one.exercise.id] ?? const []), dim),
            top: 8,
          ),
      ],
      Companions(widget.id, padding: const EdgeInsets.fromLTRB(24, 22, 24, 0)),
      AgainTogether(widget.id),
      if (next != null) ...[
        across(Semantics(header: true, child: Text('Next', style: head)), top: 22),
        across(
          Text(
            '${weekdayNames[next.day]}: ${next.routine.name}, '
            '${_unbroken('${routineMinutes(next.routine, routines.exercises)} min')}',
            style: AppType.text,
          ),
          top: 4,
        ),
      ],
      if (workout.notes.isNotEmpty) across(Text('“${workout.notes}”', style: AppType.text), top: 22),
      across(
        Wrap(
          spacing: 32,
          children: [
            QuietAction(workout.notes.isEmpty ? 'Add a note' : 'Change the note', () => _note(workout)),
            QuietAction('Fix a mistake', _correct),
            QuietAction(
              'Share a picture',
              () => openShare(context, () => sharedWorkout(widget.id), company: () => companyOf(widget.id)),
            ),
            if (whole)
              QuietAction('Share your week', () => openShare(context, () => sharedWeek(dayOf(workout.startedMs)))),
            if (_team?.keepOffer?.workout == widget.id) QuietAction('Save this workout', _keep),
          ],
        ),
        top: 14,
      ),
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

  Widget _best(Exercise exercise, String best, TextStyle dim) => Semantics(
    container: true,
    excludeSemantics: true,
    label: '${exercise.name}, ${_spoken(best)}',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(exercise.name, style: AppType.weight(650, 17)),
        Text(best, style: dim),
      ],
    ),
  );
}
