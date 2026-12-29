import 'dart:convert';

import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/published.dart';
import 'package:fit_app/team/join_page.dart';
import 'package:fit_app/team/session.dart' show TeamSession, team, teamPlan;
import 'package:fit_app/team/wire.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/you/workout_edit_page.dart';
import 'package:fit_app/workout/done_page.dart';
import 'package:fit_app/you/past_workout_page.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' as core;
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/finish_page.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/live_page.dart';
import 'package:fit_app/workout/routine_editor.dart';
import 'package:fit_app/workout/routine_page.dart';
import 'package:fit_app/workout/routine_row.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'library_support.dart' show LibraryTester;
import 'live_support.dart';
import 'online/fake.dart';
import 'support.dart';

const treadmill = 'treadmill-run';
const stretch = 'adductor-groin-stretch';

core.RoutineExercise part(core.Section section, String id, List<core.PlannedSet> sets) =>
    core.RoutineExercise(section: section, exerciseId: id, notes: '', sets: sets, alternatives: const []);

/// Five minutes of treadmill, one set of bench press, one stretch.
Future<int> full() => saveRoutine([
  part(core.Section.warmUp, treadmill, [planned(seconds: 300, rest: 0)]),
  part(core.Section.workout, bench, [planned(grams: 20000, reps: 10)]),
  part(core.Section.stretch, stretch, [planned(seconds: 30, rest: 0)]),
], name: 'Full');

extension on WidgetTester {
  Future<void> open({double textScale = 1}) async {
    await runAsync(() async => live.start(await full()));
    await show(const LivePage(), textScale: textScale);
    await pump(Settle.time);
  }

  Future<void> touch(Finder finder) async {
    await ensureVisible(finder);
    // Let the list come to rest, or the tap only stops it.
    await pump(const Duration(seconds: 1));
    await pump(const Duration(seconds: 1));
    await tap(finder);
    await answer();
    await pump(Settle.time);
  }

  Finder doneOf(String name) => find.bySemanticsLabel('Done, $name');
}

String current() => live.current?.$1.exercise.id ?? '';

void main() {
  useLiveModel();

  testWidgets('the three parts are headed, and one tap does a warm-up', (tester) async {
    await tester.open();
    for (final heading in ['Warm up', 'Workout', 'Stretch']) {
      expect(find.text(heading), findsOneWidget);
    }
    // Only what is trained is counted in sets.
    expect(find.textContaining('0 of 1 sets'), findsOneWidget);
    expect(find.text('Each side'), findsOneWidget);
    await tester.touch(tester.doneOf('Treadmill run'));
    expect(live.workout!.exercises.first.sets.single.doneAtMs, isNotNull);
    expect(current(), bench);
    expect(find.bySemanticsLabel('Treadmill run done, tap to undo'), findsOneWidget);
    await tester.touch(find.bySemanticsLabel('Treadmill run done, tap to undo'));
    expect(live.workout!.exercises.first.sets.single.doneAtMs, isNull);
  });

  testWidgets('a warm-up is skipped in one tap and taken back in one', (tester) async {
    await tester.open();
    await tester.touch(find.text('Skip warm-up'));
    expect(current(), bench);
    expect(find.text('Warm up, skipped'), findsOneWidget);
    expect(tester.doneOf('Treadmill run'), findsNothing);
    await tester.touch(find.text('Bring back'));
    expect(current(), treadmill);
    expect(tester.doneOf('Treadmill run'), findsOneWidget);
  });

  testWidgets('what was done of a warm-up stays when the rest is skipped', (tester) async {
    await tester.runAsync(
      () async => live.start(
        await saveRoutine([
          part(core.Section.warmUp, treadmill, [planned(seconds: 300, rest: 0)]),
          part(core.Section.warmUp, stretch, [planned(seconds: 30, rest: 0)]),
          part(core.Section.workout, bench, [planned(reps: 10)]),
        ]),
      ),
    );
    await tester.show(const LivePage());
    await tester.pump(Settle.time);
    await tester.touch(tester.doneOf('Treadmill run'));
    await tester.touch(find.text('Skip warm-up'));
    expect(find.text('Warm up, partly skipped'), findsOneWidget);
    expect(find.bySemanticsLabel('Treadmill run done, tap to undo'), findsOneWidget);
    expect(tester.doneOf('Adductor groin stretch'), findsNothing);
  });

  testWidgets('a routine is pictured and named by what is trained', (tester) async {
    final id = (await tester.runAsync(full))!;
    final (routine, exercises) = await tester.core(() async {
      final routine = (await store.routines()).firstWhere((r) => r.id == id);
      return (routine, {for (final e in routine.exercises) e.exerciseId: await store.exercise(id: e.exerciseId)});
    });
    expect(routinePicture(routine, exercises), pictureId(exercises[bench]!));
    expect(routineMuscles(routine, exercises), 'Chest');
    expect(routineSummary(routine, exercises), startsWith('1 exercise, about'));
  });

  testWidgets('a warm-up is not counted on the done page', (tester) async {
    await tester.open();
    await tester.touch(tester.doneOf('Treadmill run'));
    await tester.touch(find.bySemanticsLabel(RegExp(r', set 1 not done$')));
    await tester.show(DonePage(live.workout!, name: 'Full', endedMs: clock, before: const {}));
    await tester.pump(const Duration(seconds: 2));
    // One set was trained, and it was for the chest.
    expect(find.text('1'), findsOneWidget);
    expect(find.text('Trained: chest.'), findsOneWidget);
  });

  testWidgets('an exercise added to a finished workout goes before the stretch', (tester) async {
    await tester.open();
    await tester.touch(find.bySemanticsLabel(RegExp(r', set 1 not done$')));
    await tester.runAsync(live.skipRest);
    await tester.touch(tester.doneOf('Adductor groin stretch'));
    final id = live.workout!.id;
    await tester.runAsync(() => live.finish(name: 'Full', notes: '', endedMs: clock + 60000, updateRoutine: false));
    final done = await tester.core(() => store.workout(id: id));
    await tester.show(WorkoutEditPage(done, pick: (_) async => [pulldown]));
    await tester.scrollUntilVisible(find.text('Add exercises'), 200, scrollable: find.byType(Scrollable).first);
    await tester.touch(find.text('Add exercises'));
    double top(String text) => tester.getTopLeft(find.text(text, skipOffstage: false).first).dy;
    expect(top('Lat pulldown'), greaterThan(top('Dumbbell bench press')));
    expect(top('Lat pulldown'), lessThan(top('Adductor groin stretch')));
  });

  testWidgets('a warm-up with a weighted exercise asks for no weight', (tester) async {
    await tester.runAsync(
      () async => live.start(
        await saveRoutine([
          part(core.Section.warmUp, bench, [planned(reps: 10, rest: 0)]),
          part(core.Section.workout, pulldown, [planned(grams: 30000, reps: 10)]),
        ]),
      ),
    );
    await tester.show(const LivePage());
    await tester.pump(Settle.time);
    await tester.touch(tester.doneOf('Dumbbell bench press'));
    expect(live.workout!.exercises.first.sets.single.doneAtMs, isNotNull);
  });

  testWidgets('a warm-up passed over does not hold up the finish', (tester) async {
    await tester.open();
    await tester.touch(find.bySemanticsLabel(RegExp(r', set 1 not done$')));
    await tester.runAsync(live.skipRest);
    await tester.touch(tester.doneOf('Adductor groin stretch'));
    expect(find.text('Finish workout'), findsOneWidget);
  });

  testWidgets('an exercise moves only within its part', (tester) async {
    await tester.open();
    await tester.touch(find.byTooltip('More, Treadmill run'));
    expect(find.text('Move down'), findsNothing);
    expect(find.text('Move up'), findsNothing);
  });

  testWidgets('saving a routine or a finished workout unchanged keeps its parts', (tester) async {
    const parts = [core.Section.warmUp, core.Section.workout, core.Section.stretch];
    final routine = (await tester.runAsync(full))!;
    await tester.show(RoutineEditor(id: routine));
    await tester.touch(find.text('Save'));
    final saved = (await tester.core(store.routines)).firstWhere((r) => r.id == routine);
    expect(saved.exercises.map((e) => e.section), parts);

    final id = (await tester.core(() async {
      await live.start(routine);
      for (final row in live.workout!.exercises) {
        await live.complete(row.sets.single.id);
      }
      final id = live.workout!.id;
      await live.finish(name: 'Full', notes: '', endedMs: clock + 60000, updateRoutine: false);
      return id;
    }));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.show(WorkoutEditPage(await tester.core(() => store.workout(id: id))));
    await tester.touch(find.text('Save'));
    final edited = await tester.core(() => store.workout(id: id));
    expect(edited.exercises.map((e) => e.section), parts);
  });

  testWidgets('a published plan is pictured and sorted by what is trained', (tester) async {
    final listed = Published.fromJson({
      'id': 'p',
      'title': 'T',
      'about': '',
      'place': 'gym',
      'days': 1,
      'uses': 0,
      'version': 1,
      'status': 'listed',
      'author': {'id': 'a', 'name': 'A'},
      'card': {
        'week': [0, null, null, null, null, null, null],
        'routines': [
          [
            [treadmill, 300, 0],
            [bench, 30, 90],
            [stretch, 30, 0],
          ],
        ],
        'around': [
          [1, 1],
        ],
      },
    });
    final card = (await tester.core(() => Cards(fakeOnline(FakeService())).of([listed]))).single;
    expect(card.muscles, 'Chest');
    expect(card.groups, {'Chest'});
    final exercise = await tester.core(() => store.exercise(id: bench));
    expect(card.picture, pictureId(exercise));
  });

  testWidgets('who is asked into a team sees the parts', (tester) async {
    final json = (await tester.runAsync(() async {
      await live.start(await full());
      return teamPlan(live.workout!, await store.runningRows());
    }))!;
    final routine = TeamRoutine(jsonDecode(json) as Map<String, dynamic>);
    final by = (await tester.core(() async => (await signedIn(FakeService())).current))!;
    team = TeamSession(fakeOnline(FakeService()));
    addTearDown(() {
      team!.dispose();
      team = null;
    });
    await tester.show(JoinPage((by: by, host: 'Asha', routine: routine)));
    for (final heading in ['Warm up', 'Workout', 'Stretch']) {
      expect(find.text(heading), findsOneWidget);
    }
  });

  testWidgets('a routine in a list names what is trained', (tester) async {
    final id = (await tester.runAsync(full))!;
    final (routine, exercises) = await tester.core(() async {
      final routine = (await store.routines()).firstWhere((r) => r.id == id);
      return (routine, {for (final e in routine.exercises) e.exerciseId: await store.exercise(id: e.exerciseId)});
    });
    await tester.show(Material(child: RoutineRow(routine, exercises: exercises)));
    expect(find.text('Dumbbell bench press'), findsOneWidget);
  });

  testWidgets('finishing and looking back count the workout, and say how long the warm-up was', (tester) async {
    await tester.open();
    await tester.touch(tester.doneOf('Treadmill run'));
    await tester.touch(find.bySemanticsLabel(RegExp(r', set 1 not done$')));
    final check = (await tester.core(live.finishCheck))!;
    await tester.show(FinishPage(check, clock + 60000));
    expect(find.text('1 set in 1 min.'), findsOneWidget);
    expect(find.text('5 min'), findsOneWidget);

    final id = live.workout!.id;
    await tester.runAsync(() => live.finish(name: 'Full', notes: '', endedMs: clock + 60000, updateRoutine: false));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.show(PastWorkoutPage(id: id));
    expect(tester.widget<ExerciseLine>(find.byType(ExerciseLine)).ids, [bench]);
  });

  testWidgets('a session of only a warm-up is saved without counting sets', (tester) async {
    await tester.open();
    await tester.touch(tester.doneOf('Treadmill run'));
    final check = (await tester.core(live.finishCheck))!;
    await tester.show(FinishPage(check, clock + 60000));
    expect(find.text('1 min.'), findsOneWidget);
    expect(find.text('Save workout'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.show(DonePage(live.workout!, name: 'Full', endedMs: clock + 60000, before: const {}));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Sets'), findsNothing);
  });

  testWidgets('after the last working set comes the stretch, and skipping it finishes', (tester) async {
    await tester.open();
    await tester.touch(find.bySemanticsLabel(RegExp(r', set 1 not done$')));
    await tester.runAsync(live.skipRest);
    await tester.answer();
    expect(current(), stretch);
    expect(find.text('Finish workout'), findsNothing);
    await tester.touch(find.text('Skip stretching'));
    expect(find.text('Finish workout'), findsOneWidget);
    await tester.touch(find.text('Finish workout'));
    // Nothing left out is called missed.
    expect(find.byType(FinishPage), findsOneWidget);
    expect(find.text('Not done'), findsNothing);
    expect(find.textContaining('not done'), findsNothing);
    expect(find.text('Adductor groin stretch'), findsNothing);
    expect(find.text('Treadmill run'), findsNothing);
  });

  testWidgets('a held time counts down and says when it is up', (tester) async {
    await tester.open();
    await tester.touch(find.bySemanticsLabel('Start timer, Treadmill run'));
    expect(find.text('5:00 left'), findsOneWidget);
    clock += 61000;
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('3:59 left'), findsOneWidget);
    clock += 300000;
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Time is up'), findsOneWidget);
    await tester.answer();
    // Time running out does nothing by itself.
    expect(live.workout!.exercises.first.sets.single.doneAtMs, isNull);
    await tester.touch(tester.doneOf('Treadmill run'));
    expect(live.countdown, isNull);
  });

  testWidgets('the minutes of a warm-up can be changed', (tester) async {
    await tester.open();
    await tester.touch(find.bySemanticsLabel('Treadmill run, 5:00 time, type a number'));
    expect(find.text('OK'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Treadmill run, No km')), findsOneWidget);
  });

  testWidgets('at 200% text on a narrow phone all three parts can be done', (tester) async {
    await tester.open(textScale: 2);
    tester.view.physicalSize = const Size(320, 700);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.touch(tester.doneOf('Treadmill run'));
    await tester.touch(find.text('Skip stretching'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a routine page shows the parts, and one without them shows no headings', (tester) async {
    final id = (await tester.runAsync(full))!;
    final plain = (await tester.runAsync(
      () => saveRoutine([
        part(core.Section.workout, bench, [planned(reps: 10)]),
      ], name: 'Plain'),
    ))!;
    await tester.show(RoutinePage(id));
    await tester.scrollUntilVisible(find.text('Stretch'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('30 s, each side'), findsOneWidget);
    expect(find.textContaining('1 exercise, about'), findsOneWidget);
    await tester.show(RoutinePage(plain, key: const ValueKey('plain')));
    expect(find.text('Workout'), findsNothing);
  });

  testWidgets('the editor adds to a part, and dragging across a heading moves it there', (tester) async {
    final id = (await tester.runAsync(
      () => saveRoutine([
        part(core.Section.workout, bench, [planned(reps: 10)]),
        part(core.Section.workout, pulldown, [planned(reps: 10)]),
      ]),
    ))!;
    await tester.show(RoutineEditor(id: id));
    for (final label in ['Warm up', 'Add warm-up', 'Workout', 'Add exercises', 'Stretch']) {
      await tester.scrollUntilVisible(find.text(label), 100, scrollable: find.byType(Scrollable).first);
    }
    await tester.scrollUntilVisible(find.text('Warm up'), -200, scrollable: find.byType(Scrollable).first);
    // The first exercise goes up, past the heading of the workout.
    final drag = await tester.startGesture(tester.getCenter(find.byType(ReorderableDragStartListener).first));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 6; i++) {
      await drag.moveBy(const Offset(0, -20));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await drag.up();
    await tester.pumpAndSettle();
    await tester.touch(find.text('Save'));
    final saved = (await tester.core(store.routines)).firstWhere((r) => r.id == id).exercises;
    expect(saved.map((e) => (e.exerciseId, e.section)), [
      (bench, core.Section.warmUp),
      (pulldown, core.Section.workout),
    ]);
  });

  testWidgets('a warm-up has no set types to choose', (tester) async {
    final id = (await tester.runAsync(full))!;
    await tester.show(RoutineEditor(id: id));
    await tester.touch(find.text('Edit sets').first);
    await tester.touch(find.text('Set 1').first);
    expect(find.text('Clear targets'), findsOneWidget);
    expect(find.text('Drop set'), findsNothing);
  });

  testWidgets('a team is given the parts of the workout', (tester) async {
    final json = await tester.runAsync(() async {
      await live.start(await full());
      return teamPlan(live.workout!, await store.runningRows());
    });
    expect('"part": "warm-up"'.allMatches(json!), hasLength(1));
    expect('"part": "stretch"'.allMatches(json), hasLength(1));
  });
}
