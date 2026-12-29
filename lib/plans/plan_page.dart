import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/online/api.dart' show Published;
import 'package:fit_app/online/plan_parts.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/plans/wording.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/team/team_page.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/files.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/rows.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/week/day_sheet.dart';
import 'package:fit_app/week/week.dart';
import 'package:fit_app/workout/open_workout.dart';
import 'package:fit_app/workout/routine_draft.dart';
import 'package:fit_app/workout/sections.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Said on every plan's page, whoever made it.
const _safety =
    'Stop if something hurts, or if you feel chest pain or feel faint. '
    'Ask a doctor first if you have a health problem.';

/// What is in a plan, before it is used.
class PlanPage extends StatefulWidget {
  const PlanPage(this.plan, {super.key, this.keepBelow = false, this.published});
  final Plan plan;

  /// What the service says of it, when it is a published one.
  final Published? published;

  /// Return to what was being done after using it, instead of going to the Today tab.
  final bool keepBelow;

  @override
  State<PlanPage> createState() => _PlanPageState();
}

class _PlanPageState extends State<PlanPage> {
  /// The day of the week whose exercises are shown.
  int? _open;
  var _busy = false;

  Plan get _plan => widget.plan;

  Future<Map<String, Exercise>> _load() => exercisesById([
    for (final r in _plan.routines)
      for (final e in r.exercises) e.exerciseId,
  ]);

  /// Runs one thing at a time, so a double tap does not do it twice.
  Future<void> _once(Future<void> Function() job) async {
    if (_busy) return;
    _busy = true;
    try {
      await job();
    } finally {
      _busy = false;
    }
  }

  Future<void> _share() =>
      attempt(context, () async => shareFile(fileName(_plan.title), await store.writePlan(plan: _plan)));

  Future<void> _useWeek() => _once(() async {
    final messenger = ScaffoldMessenger.of(context);
    var yours = false;
    if (!await attempt(context, () async => yours = await _isYourWeek()) || !mounted) return;
    if (yours) return showNote(messenger, 'This is already your week.');
    await takeWeek(
      context,
      name: _plan.title,
      next: [for (final i in _plan.week) i == null ? null : _plan.routines[i].name],
      use: () => store.usePlanWeek(
        name: _plan.title,
        routines: _plan.routines,
        days: _plan.week,
        todayDate: dateText(today()),
      ),
      later: _saveWeek,
      keepBelow: widget.keepBelow,
    );
  });

  /// Whether the week in use has this plan's workouts on this plan's days.
  Future<bool> _isYourWeek() async {
    final week = await activeWeek();
    if (week == null) return false;
    final routines = (await loadRoutines()).byId;
    return _plan.week.indexed.every((day) {
      final (i, slot) = day;
      return _sameWorkout(slot == null ? null : _plan.routines[slot], routines[week.days[i]]);
    });
  }

  /// Weights are not part of a plan: those put in since are the person's own.
  static bool _sameWorkout(Routine? planned, Routine? mine) {
    if (planned == null || mine == null) return planned == mine;
    List<Object?> parts(Routine r) => [
      r.name.trim(),
      for (final e in r.exercises) ...[
        e.exerciseId,
        e.section,
        e.notes,
        ...e.alternatives,
        for (final s in e.sets) (s.setType, s.target.reps, s.repsMax, s.target.durationS, s.target.distanceM, s.restS),
      ],
    ];
    return listEquals(parts(planned), parts(mine));
  }

  /// Kept under My weeks, without taking the place of the one in use.
  Future<void> _saveWeek() async {
    final messenger = ScaffoldMessenger.of(context);
    Future<void> save() => store.savePlanWeek(name: _plan.title, routines: _plan.routines, days: _plan.week);
    if (!await attempt(context, save)) return;
    dataChanged.value++;
    showNote(messenger, 'Saved. It is under My weeks.');
  }

  /// The one-day workout among the person's own routines.
  Future<int> _keep() => store.keepRoutine(routine: _plan.routines.single);

  Future<void> _start() => _once(() async {
    var id = 0;
    if (!await attempt(context, () async => id = await _keep()) || !mounted) return;
    final navigator = Navigator.of(context);
    await openWorkout(context, routineId: id, onRunning: widget.keepBelow ? null : () => goHome(navigator));
  });

  Future<void> _save() => _once(() async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await attempt(context, _keep)) return;
    dataChanged.value++;
    showNote(messenger, 'Saved. It is under Mine.');
  });

  Future<void> _putOnDay() => _once(() async {
    final now = today();
    final days = daysFrom(now, 7);
    final chosen = await chooseOption<DateTime>(
      context,
      title: 'Put on a day',
      about: 'Only that date changes.',
      options: [
        for (final (i, day) in days.indexed) (day, Icons.event, i == 0 ? 'Today' : weekdayNames[day.weekday - 1], null),
      ],
    );
    if (chosen == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    if (!await attempt(context, () async => store.setDate(date: dateText(chosen), routineId: await _keep()))) return;
    showNote(messenger, '${_plan.title} is on ${weekdayNames[chosen.weekday - 1]}.');
    if (!widget.keepBelow) return goHome(navigator);
    dataChanged.value++;
    navigator.pop();
  });

  @override
  Widget build(BuildContext context) {
    final published = widget.published;
    final top = PageTop(
      back: true,
      action: published == null ? SlantButton('Share', _share) : publishedActions(context, published),
    );
    // The buttons stay at the bottom of the page, where a note lands above them.
    return Material(
      // The button of the step before was about here; a double tap must not press this one.
      child: Settle(
        child: Loader(
          header: SafeArea(child: top),
          load: _load,
          builder: (context, exercises) => Scaffold(
            body: SafeArea(
              bottom: false,
              child: Column(
                children: [
                  top,
                  Expanded(child: _body(context, exercises)),
                ],
              ),
            ),
            bottomNavigationBar: SafeArea(child: _foot(context)),
          ),
        ),
      ),
    );
  }

  Widget _foot(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
    decoration: BoxDecoration(
      border: Border(top: BorderSide(color: context.colors.line)),
    ),
    child: isOneDay(_plan)
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 4,
            children: [
              MainButton('Start now', _start, icon: Icons.play_arrow),
              Row(
                spacing: 8,
                children: [
                  Expanded(child: SlantButton('Put on a day', _putOnDay)),
                  Expanded(child: SlantButton('Save', _save)),
                ],
              ),
              TeamEntry(padding: EdgeInsets.zero, routine: (name: _plan.title, save: _keep)),
            ],
          )
        : MainButton('Use this week', _useWeek),
  );

  Widget _body(BuildContext context, Map<String, Exercise> exercises) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return ListView(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Semantics(
                header: true,
                // Already large.
                child: Text(
                  _plan.title,
                  textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
                  style: text.headlineLarge!.copyWith(fontSize: 40),
                ),
              ),
              if (widget.published case final published?)
                publishedBy(context, published)
              else if (_plan.author.isNotEmpty)
                Text('By ${_plan.author}', style: TextStyle(color: c.dim)),
              if (_plan.about.isNotEmpty) Text(_plan.about),
              Text(_safety, style: TextStyle(color: c.dim)),
              Text(
                [
                  placeName(_plan.place),
                  if (isOneDay(_plan))
                    plural(mainPart(_plan.routines.single).length, 'exercise')
                  else
                    daysAWeek(_plan.days.toInt()),
                ].join(', '),
                style: TextStyle(color: c.dim),
              ),
            ],
          ),
        ),
        if (widget.published case final published?) PublishedAbout(published),
        if (isOneDay(_plan))
          ..._exercises(context, _plan.routines.single, exercises)
        else ...[
          for (final (day, slot) in _plan.week.indexed) ..._day(context, day, slot, exercises),
          ..._unused(context, exercises),
        ],
      ],
    );
  }

  List<Widget> _day(BuildContext context, int day, int? slot, Map<String, Exercise> exercises) {
    final routine = slot == null ? null : _plan.routines[slot];
    final open = _open == day;
    return [
      Semantics(
        expanded: routine == null ? null : open,
        child: DayRow(
          day: weekdayNames[day].substring(0, 3),
          name: routine?.name ?? 'Rest',
          under: routine == null ? null : muscleLine(routine, exercises),
          picture: routine == null ? null : routinePicture(routine, exercises),
          off: routine == null,
          compact: routine == null,
          lifted: open,
          line: !open,
          onTap: routine == null ? null : () => setState(() => _open = open ? null : day),
        ),
      ),
      if (open && routine != null) ...[..._exercises(context, routine, exercises), const Divider()],
    ];
  }

  /// The routines no day of the week uses. They are saved and shared with the rest.
  List<Widget> _unused(BuildContext context, Map<String, Exercise> exercises) {
    final unused = [
      for (final (i, routine) in _plan.routines.indexed)
        if (!_plan.week.contains(i)) routine,
    ];
    return [
      if (unused.isNotEmpty) const SectionTitle('Also in this plan'),
      for (final routine in unused) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
          child: Text(routine.name, style: Theme.of(context).textTheme.titleMedium),
        ),
        ..._exercises(context, routine, exercises),
      ],
    ];
  }

  List<Widget> _exercises(BuildContext context, Routine routine, Map<String, Exercise> exercises) =>
      inSections(routine.exercises, (e) => e.section, (entry) {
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
      });
}
