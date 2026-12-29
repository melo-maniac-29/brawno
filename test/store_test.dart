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

  test('names are written in sentence case, keeping the capitals that belong', () async {
    Future<String> name(String id) async => (await exercise(id: id)).name;
    expect(await name('dumbbell-bench-press'), 'Dumbbell bench press');
    expect(await name('chest-supported-t-bar-row'), 'Chest-supported T-bar row');
    expect(await name('barbell-romanian-deadlift'), 'Barbell Romanian deadlift');
    expect(await name('ez-bar-skullcrusher'), 'EZ bar skullcrusher');
    // Search does not mind.
    expect((await exercises(search: 'ROMANIAN Deadlift')).map((e) => e.id), contains('barbell-romanian-deadlift'));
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

  test('a finished workout is started again, and the running routine is known', () async {
    final routine = await saveRoutine(
      routine: const Routine(
        id: 0,
        name: 'Legs',
        exercises: [
          RoutineExercise(
            exerciseId: 'barbell-squat',
            notes: '',
            alternatives: [],
            sets: [PlannedSet(setType: SetType.warmUp, target: Values(weightGrams: 40000, reps: 5), restS: 60)],
          ),
        ],
      ),
    );
    final first = await startWorkout(routineId: routine, nowMs: 1000);
    await completeSet(setId: first.exercises.single.sets.single.id, nowMs: 2000);
    final done = await finishWorkout(name: 'Legs', notes: '', endedMs: 3000, updateRoutine: false);
    expect(await activeRoutine(), isNull);

    final again = await repeatWorkout(workoutId: done, nowMs: 4000);
    final set = again.exercises.single.sets.single;
    expect((set.setType, set.restS, set.values.reps, set.doneAtMs), (SetType.warmUp, 60, 5, null));
    expect(await activeRoutine(), routine);
    await expectLater(repeatWorkout(workoutId: done, nowMs: 5000), throwsA(isA<AnyhowException>()));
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
