// The real Rust core through the real bridge, with the shipped exercise data.
// Build it first: cargo build --manifest-path rust/Cargo.toml
import 'dart:io';

import 'package:fit_app/src/rust/api/store.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  useRealStore();

  test('the shipped exercises load, and loading again adds nothing', () async {
    expect(await exercises(search: ''), hasLength(680));
    await syncCatalog(
      catalogJson: await File('assets/catalog.json').readAsString(),
      kindsJson: await File('assets/kinds.json').readAsString(),
      commonJson: await File('assets/common.json').readAsString(),
    );
    expect(await exercises(search: ''), hasLength(680));
    for (final group in ['Chest', 'Back', 'Legs', 'Shoulders', 'Arms', 'Core']) {
      expect(
        await exercises(search: '', group: group),
        isNotEmpty,
        reason: group,
      );
    }
  });

  test('a workout survives reopening mid-rest and ends up in history', () async {
    const set = PlannedSet(
      setType: SetType.normal,
      target: Values(weightGrams: 60000, reps: 8),
      repsMax: 12,
      restS: 90,
    );
    final routine = await saveRoutine(
      routine: const Routine(
        id: 0,
        name: 'Push',
        exercises: [
          RoutineExercise(exerciseId: 'dumbbell-bench-press', notes: '', sets: [set, set], alternatives: []),
        ],
      ),
    );
    expect(await nextRoutine(), routine);

    var workout = await startWorkout(routineId: routine, nowMs: 1000);
    final first = workout.exercises.single.sets.first;
    expect(first.values, const Values(weightGrams: 60000, reps: 8));
    workout = await completeSet(setId: first.id, nowMs: 1000000);
    expect(workout.rest?.endsAtMs, 1090000);

    await openStore(path: storePath);
    final again = (await activeWorkout())!;
    expect(again.rest, workout.rest);
    expect(again.currentSet, workout.currentSet);
    expect((await finishCheck()).undone, 1);

    final id = await finishWorkout(name: 'Push', notes: '', endedMs: 2000000, updateRoutine: false);
    expect(await activeWorkout(), isNull);
    final past = (await workouts(limit: 10)).single;
    expect((past.id, past.sets), (id, 1));
  });

  test('a refused call reaches Dart as an error with its message', () async {
    await expectLater(undoSet(setId: 1), throwsA(isA<AnyhowException>()));
    await expectLater(
      saveRoutine(
        routine: const Routine(id: 0, name: ' ', exercises: []),
      ),
      throwsA(isA<AnyhowException>()),
    );
  });

  test('the first units are kept, and saving a routine ends the welcome', () async {
    final first = await firstSettings(pounds: true, miles: true);
    expect((first.pounds, first.miles, first.welcomed), (true, true, false));
    await expectLater(
      checkRoutine(
        routine: const Routine(id: 0, name: ' ', exercises: []),
      ),
      throwsA(isA<AnyhowException>()),
    );
    await saveRoutine(
      routine: const Routine(id: 0, name: 'Push', exercises: []),
    );
    expect((await settings()).welcomed, isTrue);
  });
}
