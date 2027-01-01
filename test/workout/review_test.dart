// Warm up, workout and stretch: what an independent review of them found.
import 'package:fit_app/app.dart';
import 'package:fit_app/online/publish_page.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:fit_app/team/state.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/week/today_page.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/live_page.dart';
import 'package:fit_app/workout/routine_editor.dart';
import 'package:fit_app/workout/sections.dart';
import 'package:fit_app/you/past_workout_page.dart';
import 'package:fit_app/you/you_tab.dart';
import 'package:fit_app/progress/series.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../live_support.dart';
import '../support.dart';

const treadmill = 'treadmill-run';
const stretch = 'adductor-groin-stretch';

RoutineExercise part(Section section, String id, List<PlannedSet> sets) =>
    RoutineExercise(section: section, exerciseId: id, notes: '', sets: sets, alternatives: const []);

/// Five minutes of treadmill, two stretches of the groin, one set of bench press.
Future<int> full() => saveRoutine([
  part(Section.warmUp, treadmill, [planned(seconds: 300, rest: 0)]),
  part(Section.workout, bench, [planned(grams: 20000, reps: 10, rest: 0)]),
  part(Section.stretch, stretch, List.filled(2, planned(seconds: 30, rest: 0))),
], name: 'Full');

/// Starts [full] now, ticks the first sets of these rows, and finishes. Returns the workout's id.
Future<int> done(List<int> rows, {DateTime? at}) async {
  final start = (at ?? DateTime.now()).millisecondsSinceEpoch;
  final workout = await store.startWorkout(routineId: await full(), nowMs: start);
  for (final row in rows) {
    await store.completeSet(setId: workout.exercises[row].sets.first.id, nowMs: start);
  }
  return store.finishWorkout(name: 'Full', notes: '', endedMs: start + 60000, updateRoutine: false);
}

extension on WidgetTester {
  Future<void> open() async {
    await runAsync(() async => live.start(await full()));
    await show(const LivePage());
    await pump(Settle.time);
  }

  Future<void> touch(Finder finder) async {
    await ensureVisible(finder);
    await pump(const Duration(seconds: 1));
    await pump(const Duration(seconds: 1));
    await tap(finder);
    await answer();
    await pump(Settle.time);
  }
}

void main() {
  useLiveModel();
  setUp(() async => settings.value = await store.settings());

  test('saving a change to a done set does not bring a skipped warm-up back', () async {
    await live.start(await full());
    await live.skipPart(Section.warmUp, skipped: true);
    final press = live.workout!.exercises[1].sets.single.id;
    await live.complete(press);
    await live.select(press);
    await live.stopEditing();
    expect(live.editing, isNull);
    expect(live.workout!.exercises.first.skipped, isTrue);
    expect(live.current!.$1.exercise.id, stretch);
  });

  test('a timer goes with the part that is skipped', () async {
    await live.start(await full());
    await live.startHold(live.workout!.exercises.first.sets.single.id);
    await live.skipPart(Section.warmUp, skipped: true);
    expect(live.workout!.hold, isNull);
  });

  testWidgets('what was done of a skipped exercise stays in sight', (tester) async {
    await tester.open();
    await tester.runAsync(() async {
      await live.complete(live.workout!.exercises.last.sets.first.id);
      await live.skipPart(Section.stretch, skipped: true);
    });
    await tester.answer();
    await tester.pump(Settle.time);
    await tester.touch(find.bySemanticsLabel(RegExp(r', see all$')));
    expect(find.text('Adductor groin stretch'), findsOneWidget);
    expect(find.text('skipped'), findsOneWidget);
    expect(live.workout!.exercises.last.sets.first.doneAtMs, isNotNull);
  });

  testWidgets('all skipped and nothing done is not "All sets done"', (tester) async {
    await tester.runAsync(() async => live.start(await full()));
    await tester.runAsync(() async {
      await live.removeExercise(live.workout!.exercises[1].id);
      await live.skipPart(Section.warmUp, skipped: true);
      await live.skipPart(Section.stretch, skipped: true);
    });
    await tester.show(const LivePage());
    expect(find.textContaining('All sets done'), findsNothing);
  });

  testWidgets('the past page counts the sets trained, and none are not said', (tester) async {
    late int trained, warmed;
    await tester.runAsync(() async {
      trained = await done([0, 1, 2]);
      warmed = await done([0]);
    });
    await tester.show(PastWorkoutPage(id: trained));
    expect(find.text(bound('1 min, 1 set')), findsOneWidget);
    await tester.show(PastWorkoutPage(id: warmed, key: const ValueKey('warm-up only')));
    expect(find.text(bound('1 min')), findsOneWidget);
    expect(find.textContaining('0 sets'), findsNothing);
  });

  testWidgets('on Today a warm-up alone is not the day done', (tester) async {
    clock = DateTime.now().millisecondsSinceEpoch;
    // Today shows what was done only in a week, or on a date that was changed.
    final date = DateTime.now().toIso8601String().substring(0, 10);
    await tester.runAsync(() => store.setDate(date: date));
    await tester.runAsync(() => done([0]));
    await tester.show(const Scaffold(body: TodayPage()));
    expect(find.text('Done for today'), findsNothing);
    expect(find.text('Rest day'), findsOneWidget);
    await tester.runAsync(() => done([0, 1, 2]));
    dataChanged.value++;
    await tester.answer();
    expect(find.text('Done for today'), findsOneWidget);
    expect(find.textContaining('Full, 1 min.'), findsOneWidget);
    // While one runs, the page says where it is.
    await tester.runAsync(() async => live.start(await full()));
    dataChanged.value++;
    await tester.answer();
    expect(find.textContaining('Treadmill run'), findsOneWidget);
  });

  testWidgets('the one thing done of an exercise is not taken from a warm-up', (tester) async {
    await tester.runAsync(() async {
      await done([1], at: DateTime.now().subtract(const Duration(days: 2)));
      final light = await saveRoutine([
        part(Section.warmUp, bench, [planned(grams: 5000, reps: 15, rest: 0)]),
      ]);
      final workout = await store.startWorkout(routineId: light, nowMs: DateTime.now().millisecondsSinceEpoch);
      await store.completeSet(setId: workout.exercises.single.sets.single.id, nowMs: workout.startedMs);
      await store.finishWorkout(name: 'Light', notes: '', endedMs: workout.startedMs + 1, updateRoutine: false);
    });
    await tester.show(const Scaffold(body: YouTab()));
    await tester.answer();
    expect(find.textContaining(bound('20 kg, 10 times')), findsOneWidget);
    expect(find.textContaining('15 times'), findsNothing);
  });

  testWidgets('a warm-up added to a routine is one set', (tester) async {
    final id = (await tester.runAsync(full))!;
    await tester.show(RoutineEditor(id: id));
    await tester.touch(find.text('Add a warm-up'));
    await tester.enterText(find.byType(TextField), 'Lat pulldown');
    await tester.answer();
    await tester.touch(find.byKey(const ValueKey('lat-pulldown')));
    await tester.touch(find.text('Add 1 exercise'));
    expect(find.text('10 times'), findsOneWidget);
  });

  test('publishing keeps the part of each exercise', () async {
    await full();
    final plan = Plan(
      title: 'Full',
      about: '',
      author: 'me',
      place: Place.gym,
      days: 1,
      week: const [],
      routines: await store.routines(),
    );
    final file = await store.writePlan(plan: publishable(plan));
    final read = (await store.readPlan(json: file)).routines.single;
    expect([for (final e in read.exercises) e.section], [Section.warmUp, Section.workout, Section.stretch]);
  });

  test('a distance to warm up shows as one', () async {
    final run = await store.exercise(id: treadmill);
    const set = PlannedSet(setType: SetType.normal, target: Values(distanceM: 800), restS: 0);
    expect(aroundText(run, [set]), '0.8 km');
  });

  test('a warm-up passed by does not keep the others from seeing "Finished"', () async {
    await live.start(await full());
    for (final row in live.workout!.exercises.skip(1)) {
      for (final set in row.sets) {
        await live.complete(set.id);
      }
    }
    final rows = await store.runningRows();
    final said = stateOf(live.workout!, rows, [treadmill, bench, stretch], (e) => e.id, hideWeights: false, nowMs: 0);
    expect(said.finished, isTrue);
  });

  test('a skipped set does not keep the others from seeing "Finished"', () async {
    await live.start(await full());
    await live.complete(live.workout!.exercises[1].sets.single.id);
    await live.skipPart(Section.warmUp, skipped: true);
    await live.skipPart(Section.stretch, skipped: true);
    final rows = await store.runningRows();
    final places = [treadmill, bench, stretch];
    final said = stateOf(live.workout!, rows, places, (e) => e.id, hideWeights: false, nowMs: live.now());
    expect(said.finished, isTrue);
  });
}
