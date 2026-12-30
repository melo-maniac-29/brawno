import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/app.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/routine_editor.dart';
import 'package:fit_app/workout/routine_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Theme;

import 'library_support.dart';
import 'support.dart';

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
    final field = find.bySemanticsLabel(label);
    await tester.ensureVisible(field);
    await tester.enterText(field, text);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.answer();
  }

  testWidgets('shows the exercises and duplicates', (tester) async {
    final id = await tester.routine('Upper', [entry(bench), entry(row)]);
    await open(tester, RoutinePage(id));
    expect(find.text('Start Upper'), findsOneWidget);
    expect(find.text('Dumbbell bench press'), findsOneWidget);
    expect(find.byType(ExerciseImage), findsNothing, reason: 'words say it here');
    await tester.hit(find.text('Duplicate'));
    await tester.answer();
    expect(find.text('Start Upper copy'), findsOneWidget);
    expect((await routines(tester)).map((r) => r.name), ['Upper', 'Upper copy']);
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

  testWidgets('leaving with changes asks first, without changes it does not', (tester) async {
    await open(tester, const RoutineEditor());
    await tester.hit(find.text('Cancel'));
    expect(find.text('open'), findsOneWidget);

    await tester.hit(find.text('open'));
    await tester.enterText(find.bySemanticsLabel('Routine name'), 'Push');
    await tester.answer();
    await tester.hit(find.text('Cancel'));
    expect(find.text('Discard changes?'), findsOneWidget);
    await tester.hit(find.text('Keep editing'));
    await tester.binding.handlePopRoute(); // the system back button
    await tester.answer();
    await tester.hit(find.text('Discard'));
    expect(find.text('open'), findsOneWidget);
    expect(await routines(tester), isEmpty);
  });

  testWidgets('editing a routine shows no pictures', (tester) async {
    final id = await tester.routine('Upper', [entry(bench)]);
    await open(tester, RoutineEditor(id: id));
    expect(find.text('Dumbbell bench press'), findsOneWidget);
    expect(find.byType(ExerciseImage), findsNothing);
  });

  testWidgets('a name is required and the core says so', (tester) async {
    await open(tester, const RoutineEditor());
    await tester.hit(find.text('Save'));
    expect(find.text('Give the routine a name'), findsOneWidget);
  });

  testWidgets('a decimal comma works and bad input keeps the old value', (tester) async {
    final id = await tester.routine('Upper', [
      entry(bench, sets: [planned(grams: 20000, reps: 8)]),
    ]);
    await open(tester, RoutineEditor(id: id));
    await tester.hit(find.text('Edit sets'));
    await type(tester, 'Set 1 weight in kg', '22,5');
    for (final bad in ['', '.', '1000000']) {
      await type(tester, 'Set 1 weight in kg', bad);
      expect(find.text('22.5'), findsOneWidget, reason: bad);
    }
    await type(tester, 'Set 1 reps up to', '12');
    await tester.hit(find.text('Save'));
    final set = (await routines(tester)).single.exercises.single.sets.single;
    expect(set.target.weightGrams, 22500);
    expect(set.target.reps, 8);
    expect(set.repsMax, 12);
  });

  testWidgets('a rep range that is upside down is not saved', (tester) async {
    final id = await tester.routine('Upper', [
      entry(bench, sets: [planned(reps: 8)]),
    ]);
    await open(tester, RoutineEditor(id: id));
    await tester.hit(find.text('Edit sets'));
    await type(tester, 'Set 1 reps up to', '5');
    await tester.hit(find.text('Save'));
    expect(find.textContaining('rep range'), findsOneWidget);
    expect((await routines(tester)).single.exercises.single.sets.single.repsMax, isNull);
  });

  testWidgets('sets, type, rest, notes, alternatives and removing', (tester) async {
    final id = await tester.routine('Upper', [entry(bench), entry(row)]);
    await open(tester, RoutineEditor(id: id));
    await tester.hit(find.text('1:30').first);
    await tester.hit(find.text('2:00'));
    await tester.hit(find.text('Edit sets').first);
    await tester.hit(find.text('Set 1'));
    await tester.hit(find.text('Warm-up set'));
    await tester.hit(find.text('Add set'));
    await type(tester, 'Notes', 'Slow down');

    await tester.hit(find.text('Add').first);
    await tester.enterText(find.byType(TextField), 'machine chest press');
    await tester.answer();
    await tester.hit(find.text('Machine chest press'));
    await tester.hit(find.text('Remove exercise'));

    await tester.hit(find.text('Save'));
    final saved = (await routines(tester)).single;
    expect(saved.exercises.single.exerciseId, row);
  });

  testWidgets('keeps everything that was edited', (tester) async {
    final id = await tester.routine('Upper', [entry(bench)]);
    await open(tester, RoutineEditor(id: id));
    await tester.hit(find.text('1:30'));
    await tester.hit(find.text('2:00'));
    await tester.hit(find.text('Edit sets'));
    await tester.hit(find.text('Set 1'));
    await tester.hit(find.text('Warm-up set'));
    await tester.hit(find.text('Add set'));
    await type(tester, 'Notes', 'Slow down');
    await tester.hit(find.text('Add'));
    await tester.enterText(find.byType(TextField), 'machine chest press');
    await tester.answer();
    await tester.hit(find.text('Machine chest press'));
    await tester.hit(find.text('Save'));

    final saved = (await routines(tester)).single.exercises.single;
    expect(saved.sets.map((s) => s.restS), [120, 120, 120, 120]);
    expect(saved.sets.first.setType, SetType.warmUp);
    expect(saved.notes, 'Slow down');
    expect(saved.alternatives, ['machine-chest-press']);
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
    await tester.hit(find.text('Edit sets'));
    await type(tester, 'Set 1 weight in lb', '100');
    await tester.hit(find.text('Save'));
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
    await tester.hit(find.text('Save'));
    expect((await routines(tester)).single.exercises.map((e) => e.exerciseId), [row, bench]);
  });

  testWidgets('fields fit the kind of exercise', (tester) async {
    final id = await tester.routine('Cardio', [
      entry('treadmill-run', sets: [planned()]),
    ]);
    await open(tester, RoutineEditor(id: id));
    await tester.hit(find.text('Edit sets'));
    await type(tester, 'Set 1 distance in km', '2,5');
    await type(tester, 'Set 1 time', '12:00');
    await tester.hit(find.text('Save'));
    final target = (await routines(tester)).single.exercises.single.sets.single.target;
    expect([target.distanceM, target.durationS, target.weightGrams], [2500, 720, null]);
  });

  testWidgets('a loaded carry takes a weight and a distance in metres', (tester) async {
    final id = await tester.routine('Carry', [
      entry('dumbbell-farmer-carry', sets: [planned()]),
    ]);
    await open(tester, RoutineEditor(id: id));
    await tester.hit(find.text('Edit sets'));
    await type(tester, 'Set 1 weight in kg', '30');
    await type(tester, 'Set 1 distance in m', '40');
    await tester.hit(find.text('Save'));
    final target = (await routines(tester)).single.exercises.single.sets.single.target;
    expect([target.weightGrams, target.distanceM], [30000, 40]);
  });

  testWidgets('nothing overflows with text at 200%', (tester) async {
    final id = await tester.routine('Upper body with a very long name', [
      entry(bench, sets: [planned(grams: 142500, reps: 8, max: 12)], alternatives: [row]),
    ]);
    await open(tester, RoutinePage(id), textScale: 2);
    expect(tester.takeException(), isNull);
    await tester.hit(find.text('Edit'));
    await tester.hit(find.text('Edit sets'));
    expect(tester.takeException(), isNull);
  });
}
