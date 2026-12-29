import 'package:fit_app/library/wording.dart';
import 'package:fit_app/progress/records.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/week/week.dart';
import 'package:fit_app/week/week_strip.dart';
import 'package:material_ui/material_ui.dart';

typedef _Week = ({Week? week, List<DayPlan> days, Routines routines});

/// What the saved workout added: the week filling up, what was done and what comes next.
class DonePage extends StatelessWidget {
  const DonePage(this.workout, {super.key, required this.name, required this.endedMs, required this.before});

  /// As it was when saved.
  final Workout workout;
  final String name;
  final int endedMs;

  /// The bests of each exercise with a new one, as they were before this workout.
  final Map<String, List<ExerciseRecord>> before;

  /// A day is done by the workouts that started on it.
  DateTime get _day => dayOf(workout.startedMs);

  Future<_Week> _load() async => (week: await activeWeek(), days: await viewWeek(_day), routines: await loadRoutines());

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Loader(load: _load, builder: _body),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: MainButton('Done', () => Navigator.maybePop(context)),
          ),
        ],
      ),
    ),
  );

  Widget _body(BuildContext context, _Week data) {
    final dim = TextStyle(color: context.colors.dim);
    final today = _day.weekday - 1;
    final done = [
      for (final e in workout.exercises)
        if (e.sets.any((s) => s.doneAtMs != null)) e,
    ];
    final sets = done.expand((e) => e.sets).where((s) => s.doneAtMs != null).length;
    final minutes = ((endedMs - workout.startedMs) / 60000).round().clamp(1, 1000000);
    final muscles = {
      for (final e in done)
        if (mainMuscle(e.exercise).isNotEmpty) mainMuscle(e.exercise).toLowerCase(),
    };
    final records = newRecords(workout);
    final week = data.week;
    final next = week == null ? null : nextWorkout(data.days, week, data.routines.byId, today);
    final left = data.days.where((d) => d.day > today && d.doneWorkout == null && d.routineId != null).length;
    final whole = data.days.every((d) => d.routineId == null || d.doneWorkout != null || d.madeUp);
    final says = week == null
        ? null
        : left > 0
        ? '$left left this week'
        : (whole ? 'That is your whole week' : null);

    Widget stat(String value, String label) => Semantics(
      container: true,
      excludeSemantics: true,
      label: '$value, $label',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: Theme.of(context).textTheme.headlineLarge!.copyWith(fontSize: 44)),
          Text(label, style: dim),
        ],
      ),
    );

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Padding(padding: const EdgeInsets.fromLTRB(24, 48, 24, 0), child: BigName('$name done')),
        if (says != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
            child: Text(says, style: dim),
          ),
        const SizedBox(height: 16),
        WeekStrip(
          data.days,
          names: [for (final d in data.days) data.routines.byId[d.routineId]?.name],
          selected: today,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
          child: Wrap(
            spacing: 48,
            runSpacing: 16,
            children: [
              stat(minutesText(Duration(minutes: minutes)), 'Time'),
              stat('$sets', 'Sets'),
            ],
          ),
        ),
        if (muscles.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
            child: Text('Trained: ${muscles.join(', ')}.', style: dim),
          ),
        if (records.isNotEmpty) ...[
          const SectionTitle('New best'),
          for (final one in records)
            MergeSemantics(
              child: Ruled(
                minHeight: 76,
                child: Row(
                  spacing: 16,
                  children: [
                    SizedBox(width: 64, height: 60, child: ExerciseImage(pictureId(one.exercise))),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(one.exercise.name, style: Theme.of(context).textTheme.titleSmall),
                          Text(
                            '${one.record}${wasText(one.exercise, one.set, before[one.exercise.id] ?? const [])}',
                            style: Theme.of(context).textTheme.bodySmall!.copyWith(color: context.colors.dim),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
        if (next != null) NextWorkout(next, exercises: data.routines.exercises),
      ],
    );
  }
}
