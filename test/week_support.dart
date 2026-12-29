import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:flutter_test/flutter_test.dart';

import 'library_support.dart';
import 'live_support.dart' show clock, useLiveModel;
import 'support.dart';

/// The days of the week the tests are in: it starts on Monday 28 December 2026 and crosses the year.
DateTime date(int day) => DateTime(2026, 12, 28 + day);

const monday = '2026-12-28';

/// Makes it this time on a day of that week, 0 for Monday.
void on(int day, [int hour = 18]) => clock = DateTime(2026, 12, 28 + day, hour).millisecondsSinceEpoch;

/// A running-workout model on a clock that starts on the Thursday.
void useThursday() {
  useLiveModel();
  setUp(() => on(3));
}

extension WeekTester on WidgetTester {
  /// A routine of one exercise with numbers, so its sets can be done.
  Future<int> workoutOf(String name, String exercise) => routine(name, [
    entry(exercise, sets: [planned(grams: 20000, reps: 8), planned(grams: 20000, reps: 8)]),
  ]);

  /// Push on Monday and Friday, Pull on Tuesday, Legs on Thursday, in use since Monday.
  Future<({int push, int pull, int legs, int week})> usualWeek() async {
    final push = await workoutOf('Push', bench);
    final pull = await workoutOf('Pull', row);
    final legs = await workoutOf('Legs', 'barbell-squat');
    final week = await core(
      () => store.saveWeek(
        week: Week(id: 0, name: 'Mine', days: [push, pull, null, legs, push, null, null], active: false),
        todayDate: monday,
      ),
    );
    await core(() => store.useWeek(id: week, todayDate: monday));
    return (push: push, pull: pull, legs: legs, week: week);
  }

  /// A finished workout of [routine] on a day of the week.
  Future<int> done(int routine, int day) => core(() async {
    final start = DateTime(2026, 12, 28 + day, 10).millisecondsSinceEpoch;
    final workout = await store.startWorkout(routineId: routine, nowMs: start);
    for (final set in workout.exercises.expand((e) => e.sets)) {
      await store.completeSet(setId: set.id, nowMs: start + 1000);
    }
    return store.finishWorkout(name: workout.name, notes: '', endedMs: start + 2700000, updateRoutine: false);
  });

  Future<Week> activeWeek() async => (await core(store.weeks)).firstWhere((w) => w.active);

  Future<List<String>> routineNames() async => [for (final r in await core(store.routines)) r.name];

  /// Lets the core and the assets answer until [finder] is there.
  Future<void> until(Finder finder) async {
    for (var i = 0; i < 20 && finder.evaluate().isEmpty; i++) {
      await answer();
    }
    expect(finder, findsWidgets);
    await pump(const Duration(seconds: 1));
  }
}
