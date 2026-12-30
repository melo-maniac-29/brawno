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
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/finish_page.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/number_pad.dart';
import 'package:fit_app/workout/routine_editor.dart';
import 'package:fit_app/workout/routine_page.dart';
import 'package:fit_app/workout/routine_row.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'library_support.dart' show LibraryTester;
import 'live_support.dart';
import 'live_ui.dart';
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
  /// The full workout, running and on screen.
  Future<void> openFull({double textScale = 1}) => open(routine: full, textScale: textScale);

  /// Every set of the warm-up, the bench press and the stretch, as tapped.
  Future<void> touch(Finder finder) => LivePages(this).hit(finder);

  Future<void> timeDone() => touch(find.text('Done already'));

  Future<void> skipWarmUp() => touch(find.text('Skip the warm-up'));
}

String current() => live.current?.$1.exercise.id ?? '';

void main() {
  useLiveModel();

  testWidgets('a warm-up and a stretch can be swapped, or skipped', (tester) async {
    await tester.openFull();
    for (final skip in ['Skip the warm-up', 'Skip the stretch']) {
      final part = live.current!.$1.section;
      final swap = find.textContaining(RegExp(r'^(Machine taken\?|Another exercise)$'));
      expect(find.text(skip), findsOneWidget);
      await tester.touch(swap);
      expect(find.text('Just for today.'), findsOneWidget);
      await tester.tapAt(const Offset(20, 8));
      await tester.answer();
      await tester.pump(const Duration(seconds: 1));
      // On to the last part.
      if (part == core.Section.warmUp) {
        await tester.runAsync(() => live.select(live.workout!.exercises.last.sets.first.id));
        await tester.answer();
        await tester.ready();
      }
    }
  });

  testWidgets('the three parts are headed, and one tap does a warm-up', (tester) async {
    await tester.openFull();
    // Only what is trained is numbered.
    expect(find.text('Warm-up'), findsOneWidget);
    await tester.seeAll();
    for (final heading in ['Warm-up', 'Workout', 'Stretch']) {
      expect(find.text(heading), findsWidgets);
    }
    await tester.tapAt(const Offset(20, 8));
    await tester.answer();
    await tester.pump(const Duration(seconds: 1));
    await tester.timeDone();
    expect(live.workout!.exercises.first.sets.single.doneAtMs, isNotNull);
    expect(current(), bench);
    expect(find.text('1 of 1'), findsOneWidget);
    await tester.touch(find.text('Undo'));
    expect(live.workout!.exercises.first.sets.single.doneAtMs, isNull);
  });

  testWidgets('a warm-up is skipped in one tap and taken back in one', (tester) async {
    await tester.openFull();
    await tester.skipWarmUp();
    expect(current(), bench);
    await tester.seeAll();
    expect(find.text('skipped'), findsOneWidget);
    await tester.touch(find.text('Bring back'));
    expect(current(), treadmill);
    expect(find.text('skipped'), findsNothing);
  });

  testWidgets('what was done of a warm-up stays when the rest is skipped', (tester) async {
    await tester.open(
      routine: () => saveRoutine([
        part(core.Section.warmUp, treadmill, [planned(seconds: 300, rest: 0)]),
        part(core.Section.warmUp, stretch, [planned(seconds: 30, rest: 0)]),
        part(core.Section.workout, bench, [planned(reps: 10)]),
      ]),
    );
    await tester.timeDone();
    await tester.skipWarmUp();
    expect(current(), bench);
    final rows = live.workout!.exercises;
    expect(rows[0].sets.single.doneAtMs, isNotNull);
    expect(rows[0].skipped, isFalse);
    expect(rows[1].skipped, isTrue);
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
    await tester.openFull();
    await tester.timeDone();
    await tester.touch(done());
    await tester.show(DonePage(live.workout!, name: 'Full', endedMs: clock, before: const {}));
    await tester.pump(const Duration(seconds: 2));
    // One set was trained, and it was for the chest.
    expect(find.text('1'), findsOneWidget);
    expect(find.text('Trained: chest.'), findsOneWidget);
  });

  testWidgets('an exercise added to a finished workout goes before the stretch', (tester) async {
    await tester.openFull();
    await tester.runAsync(() async {
      await live.complete(live.workout!.exercises[1].sets.single.id);
      await live.skipRest();
      await live.complete(live.workout!.exercises.last.sets.single.id);
    });
    await tester.answer();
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
    await tester.open(
      routine: () => saveRoutine([
        part(core.Section.warmUp, bench, [planned(reps: 10, rest: 0)]),
        part(core.Section.workout, pulldown, [planned(grams: 30000, reps: 10)]),
      ]),
    );
    await tester.touch(done());
    expect(live.workout!.exercises.first.sets.single.doneAtMs, isNotNull);
  });

  testWidgets('a warm-up passed over does not hold up the finish', (tester) async {
    await tester.openFull();
    await tester.runAsync(() => live.select(live.workout!.exercises[1].sets.single.id));
    await tester.answer();
    await tester.ready();
    await tester.touch(done());
    await tester.touch(find.text('Go now'));
    await tester.timeDone();
    expect(find.text('All done'), findsOneWidget);
    expect(find.widgetWithText(BigButton, 'Finish'), findsOneWidget);
  });

  testWidgets('an exercise moves only within its part', (tester) async {
    await tester.open(
      routine: () => saveRoutine([
        part(core.Section.warmUp, treadmill, [planned(seconds: 300, rest: 0)]),
        part(core.Section.workout, bench, [planned(grams: 20000, reps: 10)]),
        part(core.Section.workout, pulldown, [planned(grams: 30000, reps: 10)]),
      ]),
    );
    await tester.seeAll();
    await tester.touch(find.text('Change order'));
    // Far above the top of its part.
    await tester.drag(find.byIcon(Icons.drag_handle).last, const Offset(0, -600));
    await tester.pumpAndSettle();
    await tester.answer();
    expect([for (final e in live.workout!.exercises) e.exercise.id], [treadmill, pulldown, bench]);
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
    await tester.openFull();
    await tester.timeDone();
    await tester.touch(done());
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
    await tester.openFull();
    await tester.timeDone();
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
    await tester.openFull();
    // The warm-up is passed over.
    await tester.runAsync(() => live.select(live.workout!.exercises[1].sets.single.id));
    await tester.answer();
    await tester.ready();
    await tester.touch(done());
    await tester.touch(find.text('Go now'));
    expect(current(), stretch);
    expect(find.widgetWithText(BigButton, 'Finish'), findsNothing);
    await tester.touch(find.text('Skip the stretch'));
    await tester.touch(find.widgetWithText(BigButton, 'Finish'));
    // Nothing left out is called missed.
    expect(find.byType(FinishPage), findsOneWidget);
    expect(find.text('Not done'), findsNothing);
    expect(find.textContaining('not done'), findsNothing);
    expect(find.text('Adductor groin stretch'), findsNothing);
    expect(find.text('Treadmill run'), findsNothing);
  });

  testWidgets('a held time counts down and says when it is up', (tester) async {
    await tester.openFull();
    await tester.touch(find.widgetWithText(BigButton, 'Start'));
    expect(find.text('5:00'), findsOneWidget);
    clock += 61000;
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('3:59'), findsOneWidget);
    clock += 300000;
    await tester.pump(const Duration(seconds: 1));
    await tester.answer();
    await tester.ready();
    expect(find.text('Time is up'), findsOneWidget);
    // Time running out does nothing by itself.
    expect(live.workout!.exercises.first.sets.single.doneAtMs, isNull);
    await tester.touch(find.widgetWithText(BigButton, 'Done'));
    expect(live.workout!.exercises.first.sets.single.doneAtMs, isNotNull);
    expect(live.workout!.hold, isNull);
  });

  testWidgets('the minutes of a warm-up can be changed', (tester) async {
    await tester.openFull();
    await tester.touch(number('5:00 time'));
    await tester.touch(find.descendant(of: find.byType(NumberPad), matching: find.text('+')));
    await tester.touch(find.text('OK'));
    expect(live.workout!.exercises.first.sets.single.values.durationS, greaterThan(300));
  });

  testWidgets('at 200% text on a narrow phone all three parts can be done', (tester) async {
    await tester.open(routine: full, textScale: 2, size: const Size(320, 700));
    expect(tester.takeException(), isNull);
    await tester.timeDone();
    await tester.touch(done());
    await tester.touch(find.text('Go now'));
    await tester.touch(find.text('Skip the stretch'));
    expect(tester.takeException(), isNull);
    expect(find.text('All done'), findsOneWidget);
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
