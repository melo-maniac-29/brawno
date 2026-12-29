import 'package:fit_app/src/rust/api/store.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:flutter_test/flutter_test.dart';

const bench = 'dumbbell-bench-press';

/// A finished workout with one done set per exercise. Returns its id.
Future<int> finished(
  String name,
  DateTime start, {
  Duration length = const Duration(minutes: 48),
  List<String> exerciseIds = const [bench],
  String notes = '',
}) async {
  await startWorkout(nowMs: start.millisecondsSinceEpoch);
  final workout = await addExercises(exerciseIds: exerciseIds);
  for (final exercise in workout.exercises) {
    final set = exercise.sets.first;
    await setValues(setId: set.id, values: const Values(weightGrams: 22500, reps: 10, durationS: 60));
    await completeSet(setId: set.id, nowMs: start.millisecondsSinceEpoch);
  }
  return finishWorkout(
    name: name,
    notes: notes,
    endedMs: start.add(length).millisecondsSinceEpoch,
    updateRoutine: false,
  );
}

extension YouTester on WidgetTester {
  /// Runs real calls into the core.
  Future<T> core<T>(Future<T> Function() call) async => (await runAsync(call)) as T;

  Future<void> tapAndAnswer(Finder finder) async {
    await ensureVisible(finder);
    await pump();
    await tap(finder);
    for (var i = 0; i < 6; i++) {
      await runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await pump(const Duration(milliseconds: 100));
    }
  }
}
