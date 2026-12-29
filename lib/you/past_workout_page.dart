import 'dart:async';

import 'package:fit_app/library/wording.dart';
import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/progress/records.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/open_workout.dart';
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

class _PastWorkoutPageState extends State<PastWorkoutPage> {
  var _deleted = false;

  Future<void> _delete() async {
    final yes = await confirm(
      context,
      title: 'Delete this workout?',
      body: 'It cannot be brought back.',
      action: 'Delete',
      cancel: 'Keep it',
    );
    if (!yes || !mounted) return;
    if (!await attempt(context, () => store.deleteWorkout(id: widget.id))) return;
    _deleted = true;
    if (mounted) Navigator.pop(context);
    dataChanged.value++;
  }

  @override
  Widget build(BuildContext context) {
    final back = TextAction('Back', () => Navigator.pop(context));
    return Scaffold(
      body: SafeArea(
        child: Loader(
          header: TopBar(left: back),
          // A deleted workout is gone; do not look for it while leaving.
          load: () => _deleted ? Completer<Workout>().future : store.workout(id: widget.id),
          builder: (context, workout) => Column(
            children: [
              TopBar(
                left: back,
                right: TextAction(
                  'Edit',
                  () =>
                      Navigator.of(context)
                          .push(MaterialPageRoute<void>(builder: (_) => WorkoutEditPage(workout, now: widget.now))),
                  end: true,
                ),
              ),
              Expanded(
                child: ListView(padding: const EdgeInsets.only(bottom: 24), children: _details(context, workout)),
              ),
            ],
          ),
        ),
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
      final text = setText(
        e.exercise.kind,
        s.values,
        pounds: units.pounds,
        miles: units.miles,
        carry: isLoadedCarry(e.exercise),
      );
      return switch (s.setType) {
        SetType.normal => text,
        SetType.warmUp => '$text (warm-up)',
        SetType.drop => '$text (drop)',
        SetType.failure => '$text (to failure)',
      };
    }

    return [
      Say(
        '${workout.name} $when. ${plural(sets, 'set')} in '
        '${minutesText(Duration(milliseconds: ended - workout.startedMs))}.',
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
        child: Text('${timeOfDayText(workout.startedMs)} to ${timeOfDayText(ended)}', style: dim),
      ),
      NewRecords(workout),
      ExerciseLine(ids.take(6).toList()),
      if (workout.notes.isNotEmpty) Padding(padding: const EdgeInsets.all(24), child: Text(workout.notes)),
      for (final e in workout.exercises)
        Ruled(
          minHeight: 80,
          onTap: () => openExercise(context, e.exercise.id),
          child: Row(
            spacing: 16,
            children: [
              SizedBox(width: 64, height: 56, child: ExerciseImage(pictureId(e.exercise))),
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
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 16,
            children: [
              TextAction('Do it again', () => openWorkout(context, again: widget.id)),
              TextAction('Delete', _delete, danger: true, end: true),
            ],
          ),
        ),
      ),
    ];
  }
}
