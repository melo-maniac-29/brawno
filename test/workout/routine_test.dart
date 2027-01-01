import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/app.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/routine_editor.dart';
import 'package:fit_app/workout/routine_exercise_editor.dart';
import 'package:fit_app/workout/routine_page.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Theme;

import '../library_support.dart';
import '../support.dart';

void main() {
  useRealStore();
  useFakeClips();

  /// The page on top of a screen that can be returned to.
  Future<void> open(WidgetTester tester, Widget page, {double textScale = 1}) async {
    await tester.show(
      Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page)),
          child: const Text('open'),
        ),
      ),
      textScale: textScale,
    );
    await tester.hit(find.text('open'));
    await tester.answer();
  }

  Future<List<Routine>> routines(WidgetTester tester) => tester.core(store.routines);

  Future<void> type(WidgetTester tester, String label, String text) async {
    final field = find.widgetWithText(TextField, label);
    await tester.ensureVisible(field);
    await tester.enterText(field, text);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.answer();
  }

  /// The sheet of a number, a choice or a note.
  Future<void> done(WidgetTester tester) => tester.hit(find.widgetWithText(BigButton, 'Done').last);

  Future<void> save(WidgetTester tester) => tester.hit(find.widgetWithText(BigButton, 'Save'));

  /// The last rows of an exercise's page are under the fold.
  Future<void> below(WidgetTester tester, String label) async {
    await tester.scrollUntilVisible(find.text(label), 200, scrollable: find.byType(Scrollable).last);
    await tester.hit(find.text(label));
  }

  /// From the list to the page of one exercise, and back.
  Future<void> exercise(WidgetTester tester, String name) => tester.hit(find.text(name));

  testWidgets('shows the exercises and copies', (tester) async {
    final id = await tester.routine('Upper', [entry(bench), entry(row)]);
    await open(tester, RoutinePage(id));
    expect(find.widgetWithText(BigButton, 'Start'), findsOneWidget);
    expect(find.text('2 exercises'), findsOneWidget);
    expect(find.text('Dumbbell press'), findsOneWidget);
    expect(find.byType(ExerciseImage), findsNothing, reason: 'words say it here');
    await tester.hit(find.text('Copy'));
    await tester.answer();
    expect(find.text('Upper copy'), findsOneWidget);
    expect((await routines(tester)).map((r) => r.name), ['Upper', 'Upper copy']);
  });

  testWidgets('the warm-up and the stretch stand closed at the end', (tester) async {
    final id = await tester.routine('Upper', [
      entry('treadmill-run', section: Section.warmUp, sets: [planned()]),
      entry(bench),
    ]);
    await open(tester, RoutinePage(id));
    expect(find.text('Warm-up, 1 exercise'), findsOneWidget);
    expect(find.text('Treadmill run'), findsNothing);
    await tester.hit(find.text('Warm-up'));
    expect(find.text('Treadmill run'), findsOneWidget);
  });

  testWidgets('deleting asks first', (tester) async {
    final id = await tester.routine('Upper', [entry(bench)]);
    await open(tester, RoutinePage(id));
    await tester.hit(find.text('Delete'));
    await tester.hit(find.text('Keep it'));
    expect(await routines(tester), hasLength(1));
    await tester.hit(find.text('Delete'));
    await tester.hit(find.widgetWithText(BigButton, 'Delete'));
    expect(await routines(tester), isEmpty);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('deleting a workout of a plan says on which days, and what becomes of them', (tester) async {
    final id = await tester.routine('Upper', [entry(bench)]);
    await tester.core(() async {
      await store.saveWeek(
        week: Week(id: 0, name: 'Mine', days: [id, null, id, null, id, null, null], active: false),
        todayDate: '2026-12-28',
      );
      await store.saveWeek(
        week: Week(id: 0, name: 'Later', days: [null, id, null, null, null, null, null], active: false),
        todayDate: '2026-12-28',
      );
    });
    await open(tester, RoutinePage(id));
    await tester.hit(find.text('Delete'));
    expect(
      find.text(
        'It is on Mondays, Wednesdays and Fridays in “Mine” and on Tuesdays in “Later”. '
        'Those days become rest days. Your past workouts stay.',
      ),
      findsOneWidget,
    );
    await tester.hit(find.widgetWithText(BigButton, 'Delete'));
    expect([for (final w in await tester.core(store.weeks)) w.days.nonNulls.length], [0, 0]);
  });

  testWidgets('one day of one plan is said as one', (tester) async {
    final id = await tester.routine('Upper', [entry(bench)]);
    await tester.core(
      () => store.saveWeek(
        week: Week(id: 0, name: 'Mine', days: [null, null, null, id, null, null, null], active: false),
        todayDate: '2026-12-28',
      ),
    );
    await open(tester, RoutinePage(id));
    await tester.hit(find.text('Delete'));
    expect(
      find.text('It is on Thursdays in “Mine”. That day becomes a rest day. Your past workouts stay.'),
      findsOneWidget,
    );
  });

  testWidgets('lists say the short names, the full one where two would be the same', (tester) async {
    const press = 'machine-horizontal-leg-press';
    final id = await tester.routine('Legs', [entry(press)]);
    await open(tester, RoutinePage(id));
    expect(find.text('Leg press'), findsOneWidget);
    await tester.hit(find.text('Change'));
    await tester.answer();
    expect(find.text('Leg press'), findsOneWidget);
    await exercise(tester, 'Leg press');
    expect(find.text('Leg press'), findsOneWidget);

    final own = await tester.core(
      () => store.createExercise(
        new_: NewExercise(name: 'Leg press', kind: Kind.weightReps, muscle: 'Quads'),
      ),
    );
    final both = await tester.routine('Both', [entry(press), entry(own.id)]);
    await tester.pumpWidget(const SizedBox());
    await open(tester, RoutinePage(both));
    expect(find.text('Machine horizontal leg press'), findsOneWidget);
    expect(find.text('Leg press'), findsOneWidget);
  });

  testWidgets('leaving with changes asks first, without changes it does not', (tester) async {
    await open(tester, const RoutineEditor());
    await tester.hit(find.byTooltip('Back'));
    expect(find.text('open'), findsOneWidget);

    await tester.hit(find.text('open'));
    await tester.enterText(find.bySemanticsLabel('Name'), 'Push');
    await tester.answer();
    await tester.hit(find.byTooltip('Back'));
    expect(find.text('Leave without saving?'), findsOneWidget);
    expect(find.text('This workout stays as it was.'), findsOneWidget);
    await tester.hit(find.text('Go on with it'));
    await tester.binding.handlePopRoute(); // the system back button
    await tester.answer();
    await tester.hit(find.text('Leave'));
    expect(find.text('open'), findsOneWidget);
    expect(await routines(tester), isEmpty);
  });

  testWidgets('changing a workout shows the picture of each exercise', (tester) async {
    final id = await tester.routine('Upper', [entry(bench)]);
    await open(tester, RoutineEditor(id: id));
    expect(find.text('Dumbbell press'), findsOneWidget);
    // The drawn target wins over the earlier rule of 1b31618: a beginner knows an exercise by its picture.
    expect(find.byType(ExerciseImage), findsOneWidget);
  });

  testWidgets('a name is required and the core says so', (tester) async {
    await open(tester, const RoutineEditor());
    await save(tester);
    expect(find.text('Give the workout a name'), findsOneWidget);
    expect(find.text('open'), findsNothing);
    expect(await routines(tester), isEmpty);
  });

  testWidgets('an old workout saved without a change loses nothing', (tester) async {
    final id = await tester.routine('Upper', [
      entry(
        bench,
        notes: 'Slow',
        sets: [
          planned(grams: 20000, reps: 8, max: 12, type: SetType.warmUp),
          planned(grams: 22500, reps: 5),
        ],
        alternatives: [row],
      ),
      entry('treadmill-run', section: Section.stretch, sets: [planned(duration: 300, distance: 1234)]),
    ]);
    String all(Routine r) => [
      for (final e in r.exercises) ...[
        e.exerciseId,
        e.section,
        e.notes,
        e.alternatives,
        for (final s in e.sets)
          (s.setType, s.restS, s.repsMax, s.target.weightGrams, s.target.reps, s.target.durationS, s.target.distanceM),
      ],
    ].join(' ');
    final before = all((await routines(tester)).single);
    await open(tester, RoutineEditor(id: id));
    await exercise(tester, 'Dumbbell press');
    await done(tester);
    await save(tester);
    expect(all((await routines(tester)).single), before);
  });

  testWidgets('minus and plus move every set, both ends of a range', (tester) async {
    final id = await tester.routine('Upper', [
      entry(bench, sets: [planned(reps: 10, max: 12), planned(reps: 10, max: 12)]),
    ]);
    await open(tester, RoutineEditor(id: id));
    await exercise(tester, 'Dumbbell press');
    expect(find.text('10 to 12'), findsOneWidget);
    await tester.hit(find.bySemanticsLabel('More, Times'));
    expect(find.text('11 to 13'), findsOneWidget);
    await tester.hit(find.bySemanticsLabel('More, Sets'));
    await done(tester);
    await save(tester);
    final sets = (await routines(tester)).single.exercises.single.sets;
    expect([for (final s in sets) (s.target.reps, s.repsMax)], List.filled(3, (11, 13)));
  });

  testWidgets('a decimal comma works and bad input keeps the old value', (tester) async {
    final id = await tester.routine('Upper', [
      entry(bench, sets: [planned(grams: 20000, reps: 8)]),
    ]);
    await open(tester, RoutineEditor(id: id));
    await exercise(tester, 'Dumbbell press');
    await tester.hit(find.text('Weight'));
    await type(tester, 'Weight in kg', '22,5');
    await done(tester);
    for (final bad in ['.', '1000000']) {
      await tester.hit(find.text('Weight'));
      await type(tester, 'Weight in kg', bad);
      await done(tester);
      expect(find.text('22.5 kg'), findsOneWidget, reason: bad);
    }
    await done(tester);
    await save(tester);
    expect((await routines(tester)).single.exercises.single.sets.single.target.weightGrams, 22500);
  });

  testWidgets('a rep range typed upside down is swapped', (tester) async {
    final id = await tester.routine('Upper', [
      entry(bench, sets: [planned(reps: 8)]),
    ]);
    await open(tester, RoutineEditor(id: id));
    await exercise(tester, 'Dumbbell press');
    await tester.hit(find.text('Times'));
    await type(tester, 'To', '5');
    await done(tester);
    expect(find.text('5 to 8'), findsOneWidget);
    await done(tester);
    await save(tester);
    final set = (await routines(tester)).single.exercises.single.sets.single;
    expect((set.target.reps, set.repsMax), (5, 8));
  });

  testWidgets('different sets open as a list, and all the same keeps the warm-up', (tester) async {
    final id = await tester.routine('Upper', [
      entry(
        bench,
        sets: [
          planned(reps: 12, type: SetType.warmUp),
          planned(reps: 10),
          planned(reps: 8, type: SetType.drop),
        ],
      ),
    ]);
    await open(tester, RoutineEditor(id: id));
    await exercise(tester, 'Dumbbell press');
    expect(find.text('Warm-up set'), findsOneWidget);
    expect(find.text('Set 2, lighter set'), findsOneWidget);
    await tester.hit(find.text('Make them all the same'));
    expect(find.text('and 1 warm-up set'), findsOneWidget);
    await done(tester);
    await save(tester);
    final sets = (await routines(tester)).single.exercises.single.sets;
    expect(
      [for (final s in sets) (s.setType, s.target.reps)],
      [(SetType.warmUp, 12), (SetType.normal, 10), (SetType.normal, 10)],
    );
  });

  testWidgets('equal sets open as two rows', (tester) async {
    final id = await tester.routine('Upper', [entry(bench)]);
    await open(tester, RoutineEditor(id: id));
    await exercise(tester, 'Dumbbell press');
    expect(find.text('Sets'), findsOneWidget);
    expect(find.text('Make the sets different'), findsOneWidget);
    expect(find.text('Set 1'), findsNothing);
  });

  testWidgets('sets, type, rest, note, stand-ins and taking out', (tester) async {
    final id = await tester.routine('Upper', [entry(bench), entry(row)]);
    await open(tester, RoutineEditor(id: id));
    await exercise(tester, 'Dumbbell press');
    await tester.hit(find.text('Rest'));
    await tester.hit(find.text('2:00'));
    await tester.hit(find.text('Make the sets different'));
    // The tap brought that row to the top; the sets stand over it.
    await tester.scrollUntilVisible(find.text('Set 1'), -100, scrollable: find.byType(Scrollable).last);
    await tester.hit(find.text('Set 1'));
    await tester.hit(find.text('Warm-up set').last);
    await tester.hit(find.text('Take the set out'));
    await tester.hit(find.text('Add a set'));
    await tester.hit(find.text('Note'));
    await tester.enterText(find.byType(TextField), 'Slow down');
    await done(tester);
    await tester.hit(find.text('If the machine is taken'));
    await tester.enterText(find.byType(TextField), 'machine chest press');
    await tester.answer();
    await tester.hit(find.text('Machine chest press'));
    await done(tester);
    await exercise(tester, 'Seated row');
    await below(tester, 'Take the exercise out');
    await save(tester);

    final saved = (await routines(tester)).single.exercises.single;
    expect(saved.exerciseId, bench);
    expect(saved.sets.map((s) => s.restS), [120, 120, 120]);
    expect(saved.notes, 'Slow down');
    expect(saved.alternatives, ['machine-chest-press']);
  });

  testWidgets('a screen reader hears which exercise it moves', (tester) async {
    final semantics = tester.ensureSemantics();
    final id = await tester.routine('Upper', [entry(bench), entry(row)]);
    await open(tester, RoutineEditor(id: id));
    for (final name in ['Dumbbell press', 'Seated row']) {
      final node = tester.getSemantics(find.text(name)).getSemanticsData();
      expect(node.label, contains(name));
      expect(
        [for (final a in node.customSemanticsActionIds ?? <int>[]) CustomSemanticsAction.getAction(a)!.label],
        containsAll(['Move up', 'Move down']),
        reason: name,
      );
    }
    semantics.dispose();
  });

  testWidgets('looking at mixed weights or rests changes none of them', (tester) async {
    final id = await tester.routine('Upper', [
      entry(
        bench,
        sets: [
          for (final g in [20000, 22500, 25000]) planned(grams: g, reps: 8, rest: g ~/ 250),
        ],
      ),
    ]);
    await open(tester, RoutineEditor(id: id));
    await exercise(tester, 'Dumbbell press');
    Future<void> look(String row) async {
      await tester.scrollUntilVisible(find.text(row), 100, scrollable: find.byType(Scrollable).last);
      await tester.hit(find.text(row));
    }

    await look('Weight');
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '');
    await done(tester);
    // What cannot be read changes nothing either.
    await look('Weight');
    await type(tester, 'Weight in kg', '.');
    await done(tester);
    await look('Rest');
    await tester.tapAt(const Offset(10, 10));
    await tester.answer();
    await done(tester);
    await save(tester);
    final sets = (await routines(tester)).single.exercises.single.sets;
    expect(sets.map((s) => s.target.weightGrams), [20000, 22500, 25000]);
    expect(sets.map((s) => s.restS), [80, 90, 100]);

    // Choosing still sets all of them.
    await tester.pumpWidget(const SizedBox());
    await open(tester, RoutineEditor(id: id));
    await exercise(tester, 'Dumbbell press');
    await look('Weight');
    await tester.hit(find.text('As last time'));
    await done(tester);
    await save(tester);
    expect((await routines(tester)).single.exercises.single.sets.map((s) => s.target.weightGrams), [null, null, null]);
  });

  testWidgets('weights are typed in pounds when that is the unit', (tester) async {
    final before = settings.value;
    addTearDown(() => settings.value = before);
    settings.value = const Settings(
      theme: Theme.system,
      pounds: true,
      miles: false,
      restS: 60,
      keepAwake: true,
      femaleBody: false,
      welcomed: true,
      noAlerts: false,
      weightSteps: {},
    );
    final id = await tester.routine('Upper', [
      entry(bench, sets: [planned()]),
    ]);
    await open(tester, RoutineEditor(id: id));
    await exercise(tester, 'Dumbbell press');
    await tester.hit(find.text('Weight'));
    await type(tester, 'Weight in lb', '100');
    await done(tester);
    await done(tester);
    await save(tester);
    expect((await routines(tester)).single.exercises.single.sets.single.target.weightGrams, 45359);
  });

  testWidgets('dragging reorders', (tester) async {
    final id = await tester.routine('Upper', [entry(bench), entry(row)]);
    await open(tester, RoutineEditor(id: id));
    final handle = find.byType(ReorderableDragStartListener).first;
    final drag = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 10; i++) {
      await drag.moveBy(const Offset(0, 40));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await drag.up();
    await tester.pumpAndSettle();
    await save(tester);
    expect((await routines(tester)).single.exercises.map((e) => e.exerciseId), [row, bench]);
  });

  testWidgets('taps alone change the order too', (tester) async {
    final id = await tester.routine('Upper', [entry(bench), entry(row)]);
    await open(tester, RoutineEditor(id: id));
    await exercise(tester, 'Dumbbell press');
    await below(tester, 'Do it later');
    expect(find.byType(SetsPage), findsNothing);
    await exercise(tester, 'Dumbbell press');
    await tester.scrollUntilVisible(find.text('Do it earlier'), 200, scrollable: find.byType(Scrollable).last);
    expect(find.text('Do it later'), findsNothing);
    await done(tester);
    await save(tester);
    expect((await routines(tester)).single.exercises.map((e) => e.exerciseId), [row, bench]);
  });

  testWidgets('the numbers fit the kind of exercise', (tester) async {
    final id = await tester.routine('Cardio', [
      entry('treadmill-run', sets: [planned()]),
    ]);
    await open(tester, RoutineEditor(id: id));
    await exercise(tester, 'Treadmill run');
    expect(find.text('Times'), findsNothing);
    expect(find.text('Weight'), findsNothing);
    await tester.hit(find.text('Distance in km'));
    await type(tester, 'Distance in km', '2,5');
    await done(tester);
    await tester.hit(find.text('Time'));
    await type(tester, 'Time', '12:00');
    await done(tester);
    await done(tester);
    await save(tester);
    final target = (await routines(tester)).single.exercises.single.sets.single.target;
    expect([target.distanceM, target.durationS, target.weightGrams], [2500, 720, null]);
  });

  testWidgets('a loaded carry takes a weight and a distance in metres', (tester) async {
    final id = await tester.routine('Carry', [
      entry('dumbbell-farmer-carry', sets: [planned()]),
    ]);
    await open(tester, RoutineEditor(id: id));
    await exercise(tester, "Dumbbell farmer carry");
    await tester.hit(find.text('Weight'));
    await type(tester, 'Weight in kg', '30');
    await done(tester);
    await tester.hit(find.text('Distance in m'));
    await type(tester, 'Distance in m', '40');
    await done(tester);
    await done(tester);
    await save(tester);
    final target = (await routines(tester)).single.exercises.single.sets.single.target;
    expect([target.weightGrams, target.distanceM], [30000, 40]);
  });

  testWidgets('nothing overflows with text at 200%', (tester) async {
    final id = await tester.routine('Upper body with a very long name', [
      entry(bench, sets: [planned(grams: 142500, reps: 8, max: 12)], alternatives: [row]),
    ]);
    await open(tester, RoutinePage(id), textScale: 2);
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.answer();
    expect(tester.takeException(), isNull);
    await tester.hit(find.text('Change'));
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.text('Dumbbell press'),
      100,
      scrollable: find.descendant(of: find.byType(ReorderableListView), matching: find.byType(Scrollable)).first,
    );
    await exercise(tester, 'Dumbbell press');
    expect(tester.takeException(), isNull);
    final list = find.byType(Scrollable).last;
    await tester.scrollUntilVisible(find.text('Make the sets different'), 100, scrollable: list);
    await tester.hit(find.text('Make the sets different'));
    await tester.scrollUntilVisible(find.text('Set 1'), -100, scrollable: list);
    await tester.hit(find.text('Set 1'));
    expect(tester.takeException(), isNull);
  });
}
