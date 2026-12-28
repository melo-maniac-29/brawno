import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/you/dates.dart';
import 'package:fit_app/you/parts.dart';
import 'package:fit_app/you/values.dart';
import 'package:fit_app/you/workout_edit_page.dart';
import 'package:material_ui/material_ui.dart';

Future<void> openPastWorkout(BuildContext context, int id, {DateTime Function() now = DateTime.now}) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PastWorkoutPage(id: id, now: now),
      ),
    );

/// One finished workout.
class PastWorkoutPage extends StatefulWidget {
  const PastWorkoutPage({super.key, required this.id, this.now = DateTime.now});
  final int id;
  final DateTime Function() now;

  @override
  State<PastWorkoutPage> createState() => _PastWorkoutPageState();
}

class _PastWorkoutPageState extends State<PastWorkoutPage> with Reloads<PastWorkoutPage, Workout> {
  @override
  Future<Workout> fetch() => store.workout(id: widget.id);

  Future<void> _delete() async {
    final yes = await confirm(
      context,
      title: 'Delete this workout?',
      body: 'It cannot be brought back.',
      yes: 'Delete',
      no: 'Keep it',
    );
    if (!yes || !mounted) return;
    // Loading what was just deleted would only fail.
    dataChanged.removeListener(reload);
    try {
      await store.deleteWorkout(id: widget.id);
    } catch (error) {
      dataChanged.addListener(reload);
      if (mounted) showError(context, error);
      return;
    }
    dataChanged.value++;
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final workout = data;
    return SubPage(
      top: TopBar(
        left: TextAction('Back', () => Navigator.pop(context)),
        right: workout == null
            ? null
            : TextAction(
                'Edit',
                () =>
                    Navigator.of(context)
                        .push(MaterialPageRoute<void>(builder: (_) => WorkoutEditPage(workout, now: widget.now))),
              ),
      ),
      child: ListView(
        padding: const EdgeInsets.only(bottom: 20),
        children: [
          if (problem != null) ErrorNote(problem!, reload),
          if (workout != null) ..._details(context, workout),
        ],
      ),
    );
  }

  List<Widget> _details(BuildContext context, Workout workout) {
    final dim = TextStyle(color: context.colors.dim);
    final small = Theme.of(context).textTheme.bodySmall!.copyWith(color: context.colors.dim);
    final now = widget.now();
    final ended = workout.endedMs ?? workout.startedMs;
    final day = relativeDay(dayOf(workout.startedMs), now);
    final when = day == 'Today' || day == 'Yesterday' ? day.toLowerCase() : 'on $day';
    final sets = workout.exercises.fold(0, (total, e) => total + e.sets.length);
    final ids = {for (final e in workout.exercises) e.exercise.id};
    final units = settings.value;

    String describe(WorkoutExercise e, WorkoutSet s) {
      final text = setText(e.exercise.kind, s.values, pounds: units.pounds, miles: units.miles);
      return switch (s.setType) {
        SetType.normal => text,
        SetType.warmUp => '$text (warm-up)',
        SetType.drop => '$text (drop)',
        SetType.failure => '$text (to failure)',
      };
    }

    return [
      Say(
        '${workout.name} $when. ${counted(sets, 'set')} in '
        '${minutesText(Duration(milliseconds: ended - workout.startedMs))}.',
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
        child: Text('${timeOfDayText(workout.startedMs)} to ${timeOfDayText(ended)}', style: dim),
      ),
      ExerciseLine(ids.take(6).toList()),
      if (workout.notes.isNotEmpty)
        Padding(padding: const EdgeInsets.fromLTRB(20, 14, 20, 14), child: Text(workout.notes)),
      for (final e in workout.exercises)
        Ruled(
          onTap: () => openExercise(context, e.exercise.id),
          child: Row(
            spacing: 14,
            children: [
              SizedBox(width: 62, height: 56, child: ExerciseImage(e.exercise.id)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(e.exercise.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(e.sets.map((s) => describe(e, s)).join(', '), style: small),
                    if (e.notes.isNotEmpty) Text(e.notes, style: small),
                  ],
                ),
              ),
            ],
          ),
        ),
      Ruled(
        minHeight: 56,
        child: Align(alignment: Alignment.centerRight, child: TextAction('Delete', _delete, danger: true)),
      ),
    ];
  }
}
