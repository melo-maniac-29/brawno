// The real Rust core through the real bridge, with the shipped exercise data.
// Build it first: cargo build --manifest-path rust/Cargo.toml
import 'dart:io';

import 'package:fit_app/src/rust/api/store.dart';
import 'package:fit_app/src/rust/api/store.dart' as store show recentExerciseIds;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  useRealStore();

  test('equipment describes shipped exercises and stays unknown for custom ones', () async {
    final all = await exercises(search: '');
    expect(all.map((e) => e.id).toSet(), hasLength(680));
    for (final e in all) {
      expect(e.equipment, isNotEmpty, reason: e.id);
      expect(e.equipment.toSet(), hasLength(e.equipment.length), reason: e.id);
      if (e.equipment.contains('No equipment')) expect(e.equipment, hasLength(1), reason: e.id);
    }
    expect((await exercise(id: 'dumbbell-bench-press')).equipment, ['Dumbbells', 'Bench']);
    expect((await exercise(id: 'push-up')).equipment, ['No equipment']);
    expect((await exercise(id: 'shadow-boxing')).equipment, ['No equipment']);
    expect((await exercise(id: 'machine-chest-press')).equipment, ['Machine']);
    expect((await exercise(id: 'dumbbell-leg-curl')).equipment, ['Dumbbells', 'Bench']);
    expect((await exercise(id: 'machine-seated-cable-row')).equipment, ['Cable']);
    expect((await exercise(id: 'lat-pulldown')).equipment, ['Machine']);
    expect((await exercise(id: 'band-assisted-pull-up')).equipment, containsAll(['Bands', 'Pull-up bar']));
    final own = await createExercise(
      new_: const NewExercise(name: 'My press', kind: Kind.weightReps, muscle: 'Chest', clipId: 'dumbbell-bench-press'),
    );
    expect(own.equipment, isEmpty);
  });

  test('recent includes finished exercises once', () async {
    const older = 'barbell-squat', newer = 'dumbbell-bench-press';
    var time = 1000;
    for (final id in [newer, older, newer, 'barbell-deadlift']) {
      await startWorkout(nowMs: time++);
      final set = (await addExercises(exerciseIds: [id])).exercises.single.sets.first;
      await setValues(setId: set.id, values: const Values(weightGrams: 20000, reps: 5));
      await completeSet(setId: set.id, nowMs: time++);
      if (id != 'barbell-deadlift') {
        await finishWorkout(name: 'Lift', notes: '', endedMs: time++, updateRoutine: false);
      }
    }
    expect(await store.recentExerciseIds(limit: 3), [newer, older]);
  });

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
      expect(await writeCsv(), contains('"Dumbbell bench press",1,normal,20,5'));
    });
  });
}
