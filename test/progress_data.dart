import 'package:fit_app/src/rust/api/store.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';

/// A finished workout with one set of [exercise] done. Returns its id.
Future<int> lifted(
  DateTime start, {
  String exercise = 'dumbbell-bench-press',
  int? grams = 20000,
  int? reps = 10,
  int? seconds,
}) async {
  await startWorkout(nowMs: start.millisecondsSinceEpoch);
  final workout = await addExercises(exerciseIds: [exercise]);
  final set = workout.exercises.single.sets.first;
  await setValues(
    setId: set.id,
    values: Values(weightGrams: grams, reps: reps, durationS: seconds),
  );
  await completeSet(setId: set.id, nowMs: start.millisecondsSinceEpoch);
  return finishWorkout(
    name: 'Upper',
    notes: '',
    endedMs: start.add(const Duration(minutes: 40)).millisecondsSinceEpoch,
    updateRoutine: false,
  );
}
