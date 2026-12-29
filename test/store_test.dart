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

  group('progress and data', () {
    /// A finished workout with one done set of the bench press.
    Future<int> bench(int startMs, int grams) async {
      await startWorkout(nowMs: startMs);
      final set = (await addExercises(exerciseIds: ['dumbbell-bench-press'])).exercises.single.sets.first;
      await setValues(
        setId: set.id,
        values: Values(weightGrams: grams, reps: 5),
      );
      await completeSet(setId: set.id, nowMs: startMs + 1);
      return finishWorkout(name: 'Push', notes: '', endedMs: startMs + 10, updateRoutine: false);
    }

    test('a set says which records it broke', () async {
      await bench(1000, 20000);
      final id = await bench(2000, 25000);
      final set = (await workout(id: id)).exercises.single.sets.single;
      expect(set.records, contains(RecordKind.heaviestWeight));
    });

    test('exerciseHistory comes in pages', () async {
      final first = await bench(1000, 20000);
      final second = await bench(2000, 20000);
      final page = await exerciseHistory(exerciseId: 'dumbbell-bench-press', limit: 1);
      expect(page.single.workoutId, second);
      final next = await exerciseHistory(
        exerciseId: 'dumbbell-bench-press',
        beforeMs: page.single.startedMs,
        beforeId: page.single.workoutId,
        limit: 1,
      );
      expect(next.single.workoutId, first);
    });

    test('exerciseRecords', () async {
      final id = await bench(1000, 20000);
      final records = await exerciseRecords(id: 'dumbbell-bench-press');
      expect(
        (records.first.kind, records.first.value, records.first.workoutId),
        (RecordKind.heaviestWeight, 20000, id),
      );
    });

    test('exerciseProgress', () async {
      await bench(1000, 20000);
      final points = await exerciseProgress(id: 'dumbbell-bench-press', fromMs: 0);
      expect((points.single.weightGrams, points.single.volume), (20000, 100000));
    });

    test('mostDone', () async {
      await bench(1000, 20000);
      final most = await mostDone(fromMs: 0, limit: 3);
      expect((most.single.exercise.id, most.single.workouts), ('dumbbell-bench-press', 1));
    });

    test('muscleSets', () async {
      await bench(1000, 20000);
      final sets = await muscleSets(fromMs: 0, toMs: 5000);
      expect((sets.single.muscle, sets.single.sets), ('Chest', 1));
    });

    test('addBodyWeight, changeBodyWeight, deleteBodyWeight and bodyWeights', () async {
      final id = await addBodyWeight(grams: 80000, atMs: 1000);
      await changeBodyWeight(weight: BodyWeight(id: id, grams: 79000, atMs: 1000));
      expect((await bodyWeights(fromMs: 0, toMs: 2000)).single.grams, 79000);
      await deleteBodyWeight(id: id);
      expect(await bodyWeights(fromMs: 0, toMs: 2000), isEmpty);
    });

    test('writeBackup, lookAtBackup and restoreBackup', () async {
      await bench(1000, 20000);
      final backup = await writeBackup(nowMs: 5000);
      final inside = await lookAtBackup(json: backup);
      expect((inside.madeMs, inside.workouts, inside.firstWorkoutMs), (5000, 1, 1000));
      await bench(2000, 25000);
      await restoreBackup(json: backup);
      expect(await workouts(limit: 10), hasLength(1));
      expect(await writeBackup(nowMs: 5000), backup);
      await expectLater(restoreBackup(json: 'nonsense'), throwsA(isA<AnyhowException>()));
    });

    test('writeCsv', () async {
      await bench(1000, 20000);
      expect(await writeCsv(), contains('"Dumbbell Bench Press",1,normal,20,5'));
    });
  });
}
