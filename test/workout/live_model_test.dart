import 'package:fit_app/app.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/set_words.dart';
import 'package:flutter_test/flutter_test.dart';

import '../live_support.dart';
import '../support.dart';

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  useLiveModel();

  setUp(() async {
    await live.start(await upper());
    await settle();
    alert.log.clear();
  });

  test('logging and undo clear an opened empty exercise', () async {
    await live.removeSet(live.workout!.exercises.last.sets.single.id);
    final empty = live.workout!.exercises.last;
    expect(empty.sets, isEmpty);
    await live.open(empty);
    expect(live.openedExercise, empty.id);
    final id = live.benchSets.first.id;
    await live.complete(id);
    expect(live.current!.$2, 1);
    expect(live.openedExercise, isNull);
    await live.open(empty);
    await live.undo(id);
    expect(live.openedExercise, isNull);
    await live.complete(live.benchSets[1].id);
    await live.complete(live.benchSets[2].id);
    await live.open(empty);
    expect(live.workout!.currentSet, id);
    await live.complete(id);
    expect(live.openedExercise, isNull);
  });

  test('two completes at once finish one set and start one rest', () async {
    final id = live.benchSets[0].id;
    final first = live.complete(id);
    clock += 500;
    await Future.wait([first, live.complete(id)]);
    await settle();
    expect(live.done, 1);
    expect(live.workout!.rest!.endsAtMs, 1090500);
    expect(alert.log, ['1090500 Dumbbell press, set 2 of 3']);
  });

  test('the rest alert names the exercise as the page does', () async {
    await live.discard();
    await live.start(
      await saveRoutine([item('machine-horizontal-leg-press', List.filled(3, planned(grams: 40000, reps: 10)))]),
    );
    await settle();
    alert.log.clear();
    final row = live.workout!.exercises.single;
    await live.complete(row.sets.first.id);
    await settle();
    final name = headingName(live.workout!, row.exercise);
    expect(name, isNot(row.exercise.name));
    expect(alert.log.single, endsWith(' $name, set 2 of 3'));
  });

  test('while the workout page is watched the alert comes without the banner, and only then', () async {
    live.watch(true);
    await live.complete(live.benchSets[0].id);
    await settle();
    expect((alert.at, alert.quiet), (1090000, true));
    live.watch(false);
    await settle();
    expect((alert.at, alert.quiet), (1090000, false));
    expect(alert.log, isNot(contains('cancel')), reason: 'moved in one step, never without one');
    live.watch(true);
    await settle();
    expect(alert.quiet, true);
  });

  test('leaving the page after the rest rang leaves the alert alone', () async {
    live.watch(true);
    await live.complete(live.benchSets[0].id);
    await settle();
    alert.log.clear();
    clock = 1090000;
    live.watch(false);
    await settle();
    expect(alert.log, isEmpty);
  });

  test('changes run in order and each sees the one before it', () async {
    final id = live.benchSets[0].id;
    await Future.wait([for (var i = 0; i < 3; i++) live.setValues(id, (v) => v.change(grams: v.weightGrams! + 2500))]);
    expect(live.benchSets[0].values.weightGrams, 30000);
  });

  test('undo, skip and removing the set cancel the alert; +15 moves it', () async {
    final id = live.benchSets[0].id;
    for (final stop in [() => live.undo(id), live.skipRest, () => live.removeSet(live.benchSets[0].id)]) {
      await live.complete(live.benchSets[0].id);
      await settle();
      expect(alert.at, 1090000);
      await live.changeRest(15);
      await settle();
      expect(alert.at, 1105000);
      await stop();
      await settle();
      expect(alert.at, null);
      expect(alert.log.last, 'cancel');
      if (live.benchSets.length == 3 && live.benchSets[0].doneAtMs != null) await live.undo(live.benchSets[0].id);
    }
  });

  test('going to another set keeps the rest, and the alert names the set gone to', () async {
    await live.complete(live.benchSets[0].id);
    await live.select(live.workout!.exercises[1].sets.first.id);
    await settle();
    expect(alert.at, 1090000);
    expect(alert.log.last, '1090000 Lat pulldown');
  });

  test('−15 past the end stops the rest and its alert', () async {
    await live.complete(live.benchSets[0].id);
    for (var i = 0; i < 6; i++) {
      await live.changeRest(-15);
    }
    await settle();
    expect(live.restLeft, null);
    expect(alert.at, null);
  });

  test('discarding and finishing cancel the alert and tell the lists', () async {
    final before = dataChanged.value;
    await live.complete(live.benchSets[0].id);
    expect(await live.finish(name: 'Upper', notes: '', endedMs: 1060000, updateRoutine: false), true);
    await settle();
    expect(live.workout, null);
    expect(alert.at, null);
    expect(dataChanged.value, before + 1);

    await live.start(null);
    await live.addExercises([bench]);
    await live.setValues(live.benchSets[0].id, (v) => v.change(reps: 8));
    await live.complete(live.benchSets[0].id);
    await settle();
    expect(alert.at, isNotNull);
    expect(await live.discard(), true);
    await settle();
    expect(alert.at, null);
    expect(await store.activeWorkout(), null);
  });

  test('a second finish does nothing', () async {
    await live.complete(live.benchSets[0].id);
    Future<bool> save() => live.finish(name: 'Upper', notes: '', endedMs: 1060000, updateRoutine: false);
    expect(await Future.wait([save(), save()]), [true, true]);
    expect(live.error, null);
    expect(await store.workouts(limit: 10), hasLength(1));
  });

  test('reopening mid-rest gives the same set, the time left and the alert', () async {
    await live.complete(live.benchSets[0].id);
    final current = live.workout!.currentSet;
    await store.openStore(path: storePath);
    live = newModel();
    alert.at = null; // a force stop takes the alarm with it
    clock += 30000;
    await live.load();
    await settle();
    expect(live.workout!.currentSet, current);
    expect(live.restLeft, const Duration(seconds: 60));
    expect(alert.at, 1090000);
  });

  test('reopening after the rest ran out shows no timer and sets no alert', () async {
    await live.complete(live.benchSets[0].id);
    live = newModel();
    alert.at = null;
    clock += 200000;
    await live.load();
    await settle();
    expect(live.restLeft, null);
    expect(alert.at, null);
  });

  test('a refusal from the core is kept in plain words and changes nothing', () async {
    final before = live.workout;
    expect(await live.setValues(live.benchSets[0].id, (v) => v.change(reps: -1)), false);
    expect(live.error, 'Numbers cannot be negative');
    expect(live.workout, before);
  });

  test('a failing alert is reported and the timer still runs', () async {
    live = LiveModel(alert: _BrokenAlert(), now: () => clock);
    await live.load();
    await live.complete(live.benchSets[0].id);
    await settle();
    expect(live.error, startsWith('The rest alert could not be set'));
    expect(live.restLeft, const Duration(seconds: 90));
  });
}

class _BrokenAlert extends FakeAlert {
  @override
  Future<void> schedule(int atMs, String body, {required String title, bool quiet = false, String? clock}) async =>
      throw StateError('no');
}
