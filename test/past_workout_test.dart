import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/app.dart';
import 'package:fit_app/src/rust/api/store.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/live_page.dart';
import 'package:fit_app/you/past_workout_page.dart';
import 'package:fit_app/you/workout_edit_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'live_support.dart' show useLiveModel;
import 'support.dart';
import 'you_data.dart';

void main() {
  useLiveModel();

  final start = DateTime(2026, 12, 28, 18);
  final now = DateTime(2026, 12, 29, 9);

  Future<int> open(WidgetTester tester, {double textScale = 1, bool dark = true}) async {
    final id = await tester.core(() => finished('Pull', start, notes: 'Felt good'));
    await tester.show(
      Builder(
        builder: (context) => Center(
          child: TextButton(
            onPressed: () => openPastWorkout(context, id, now: () => now),
            child: const Text('open'),
          ),
        ),
      ),
      textScale: textScale,
      dark: dark,
    );
    await tester.tapAndAnswer(find.text('open'));
    return id;
  }

  Finder field(String key) => find.byKey(ValueKey(key));
  String textOf(WidgetTester tester, String key) =>
      tester.widget<EditableText>(find.descendant(of: field(key), matching: find.byType(EditableText))).controller.text;

  testWidgets('shows every exercise and set, the time and the notes', (tester) async {
    await open(tester);
    expect(find.text('Pull yesterday. 1 set in 48 min.'), findsOneWidget);
    expect(find.text('Dumbbell bench press'), findsOneWidget);
    expect(find.text('22.5 kg × 10'), findsOneWidget);
    expect(find.text('Felt good'), findsOneWidget);
    expect(find.text('18:00 to 18:48'), findsOneWidget);
  });

  testWidgets('a workout that cannot be loaded says so', (tester) async {
    await tester.show(const PastWorkoutPage(id: 99));
    expect(find.text('Try again'), findsOneWidget);
    expect(find.textContaining('AnyhowException'), findsNothing);
    expect(find.textContaining('workout'), findsWidgets);
  });

  testWidgets('do it again starts the same exercises and opens them', (tester) async {
    await open(tester);
    await tester.tapAndAnswer(find.text('Do it again'));
    await tester.answer();
    final running = (await tester.core(activeWorkout))!;
    expect(running.name, 'Pull');
    expect(running.exercises.single.exercise.id, bench);
    expect(running.exercises.single.sets.single.values.reps, 10);
    expect(find.byType(LivePage), findsOneWidget);
  });

  testWidgets('do it again while a workout runs says so and opens the running one', (tester) async {
    await open(tester);
    final other = await tester.core(() => startWorkout(nowMs: 1));
    await tester.core(live.load); // as the app does when it starts
    await tester.tapAndAnswer(find.text('Do it again'));
    await tester.answer();
    expect(find.text('A workout is already running. Finish it first.'), findsOneWidget);
    expect((await tester.core(activeWorkout))!.id, other.id);
    expect(find.byType(LivePage), findsOneWidget);
  });

  testWidgets('delete asks first', (tester) async {
    final id = await open(tester);
    await tester.tapAndAnswer(find.text('Delete'));
    expect(find.text('Delete this workout?'), findsOneWidget);
    await tester.tapAndAnswer(find.text('Keep it'));
    expect((await tester.core(() => workout(id: id))).name, 'Pull');

    final before = dataChanged.value;
    await tester.tapAndAnswer(find.text('Delete'));
    await tester.tapAndAnswer(find.widgetWithText(BigButton, 'Delete'));
    expect(find.byType(PastWorkoutPage), findsNothing);
    expect(await tester.core(() => workouts(limit: 10)), isEmpty);
    expect(dataChanged.value, before + 1);
  });

  testWidgets('an edit is saved in one go', (tester) async {
    final id = await open(tester);
    await tester.tapAndAnswer(find.text('Edit'));
    await tester.enterText(field('name'), 'Back day');
    await tester.enterText(field('weight 0 0'), '25,5');
    await tester.enterText(field('reps 0 0'), '8');
    await tester.tapAndAnswer(find.text('Add set'));
    expect(textOf(tester, 'weight 0 1'), '25.5', reason: 'a new set copies the one above');
    await tester.enterText(field('reps 0 1'), '6');
    await tester.enterText(field('notes'), 'Heavier');
    expect((await tester.core(() => workout(id: id))).name, 'Pull', reason: 'nothing is saved before Save');

    final before = dataChanged.value;
    await tester.tapAndAnswer(find.text('Save'));
    final saved = await tester.core(() => workout(id: id));
    expect(saved.name, 'Back day');
    expect(saved.notes, 'Heavier');
    expect(saved.exercises.single.sets.map((s) => (s.values.weightGrams, s.values.reps)), [(25500, 8), (25500, 6)]);
    expect(saved.startedMs, start.millisecondsSinceEpoch);
    expect(dataChanged.value, before + 1);
    expect(find.text('25.5 kg × 8, 25.5 kg × 6'), findsOneWidget);
  });

  testWidgets('a loaded carry takes a weight and a distance in metres', (tester) async {
    final id = await tester.core(() => finished('Carry', start, exerciseIds: ['dumbbell-farmer-carry']));
    await tester.show(WorkoutEditPage(await tester.core(() => workout(id: id))));
    await tester.enterText(field('weight 0 0'), '30');
    await tester.enterText(field('distance 0 0'), '40');
    await tester.tapAndAnswer(find.text('Save'));
    final set = (await tester.core(() => workout(id: id))).exercises.single.sets.single.values;
    expect((set.weightGrams, set.distanceM), (30000, 40));
  });

  testWidgets('bad input keeps the old value', (tester) async {
    final id = await open(tester);
    await tester.tapAndAnswer(find.text('Edit'));
    for (final bad in ['', '.', '1000000', 'heavy']) {
      await tester.enterText(field('weight 0 0'), bad);
      await tester.enterText(field('reps 0 0'), bad == '1000000' ? bad : '');
    }
    // Leaving the field shows the value that is kept.
    await tester.tap(field('name'));
    await tester.pump();
    expect(textOf(tester, 'weight 0 0'), '22.5');
    await tester.tapAndAnswer(find.text('Save'));
    final saved = (await tester.core(() => workout(id: id))).exercises.single.sets.single.values;
    expect((saved.weightGrams, saved.reps), (22500, 10));
  });

  testWidgets('a refused save says why and changes nothing', (tester) async {
    final id = await open(tester);
    await tester.tapAndAnswer(find.text('Edit'));
    await tester.enterText(field('name'), 'Back day');
    await tester.enterText(field('reps 0 0'), '0');
    await tester.tapAndAnswer(find.text('Save'));
    expect(find.text('Enter the reps first'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget, reason: 'still editing');
    expect((await tester.core(() => workout(id: id))).name, 'Pull');
  });

  testWidgets('sets and exercises can be removed; an empty workout is refused', (tester) async {
    final id = await open(tester);
    await tester.tapAndAnswer(find.text('Edit'));
    await tester.tapAndAnswer(find.byTooltip('Remove set 1 of Dumbbell bench press'));
    await tester.tapAndAnswer(find.text('Save'));
    expect(find.text('A workout needs at least one set'), findsOneWidget);
    expect((await tester.core(() => workout(id: id))).exercises, hasLength(1));
  });

  testWidgets('an exercise can be added and another removed', (tester) async {
    final id = await tester.core(() => finished('Pull', start));
    final before = await tester.core(() => workout(id: id));
    await tester.show(WorkoutEditPage(before, pick: (_) async => ['lat-pulldown']));
    await tester.tapAndAnswer(find.text('Add exercises'));
    await tester.enterText(field('weight 1 0'), '40');
    await tester.enterText(field('reps 1 0'), '12');
    await tester.tapAndAnswer(find.byTooltip('Remove Dumbbell bench press'));
    await tester.tapAndAnswer(find.text('Save'));
    final saved = await tester.core(() => workout(id: id));
    expect(saved.exercises.single.exercise.id, 'lat-pulldown');
    expect(saved.exercises.single.sets.single.values, const Values(weightGrams: 40000, reps: 12));
  });

  testWidgets('leaving with changes asks first', (tester) async {
    final id = await open(tester);
    await tester.tapAndAnswer(find.text('Edit'));
    await tester.tapAndAnswer(find.text('Cancel'));
    expect(find.text('Edit'), findsOneWidget, reason: 'nothing changed, so no question');

    await tester.tapAndAnswer(find.text('Edit'));
    await tester.enterText(field('name'), 'Back day');
    await tester.pump();
    await tester.tapAndAnswer(find.text('Cancel'));
    await tester.tapAndAnswer(find.text('Keep editing'));
    expect(textOf(tester, 'name'), 'Back day');

    await tester.binding.handlePopRoute(); // the phone's back button
    await tester.answer();
    await tester.tapAndAnswer(find.text('Discard changes'));
    expect(find.text('Edit'), findsOneWidget);
    expect((await tester.core(() => workout(id: id))).name, 'Pull');
  });

  testWidgets('start and end can be changed; moving the start keeps the length', (tester) async {
    final id = await open(tester);
    await tester.tapAndAnswer(find.text('Edit'));
    await tester.tapAndAnswer(find.text('Started'));
    await tester.tapAndAnswer(find.text('27'));
    await tester.tapAndAnswer(find.text('OK')); // date
    await tester.tapAndAnswer(find.text('OK')); // time
    await tester.tapAndAnswer(find.text('Save'));
    final saved = await tester.core(() => workout(id: id));
    expect(saved.startedMs, DateTime(2026, 12, 27, 18).millisecondsSinceEpoch);
    expect(saved.endedMs, DateTime(2026, 12, 27, 18, 48).millisecondsSinceEpoch);
  });

  testWidgets('an end before the start is refused', (tester) async {
    await open(tester);
    await tester.tapAndAnswer(find.text('Edit'));
    await tester.tapAndAnswer(find.text('Ended'));
    await tester.tapAndAnswer(find.text('27'));
    await tester.tapAndAnswer(find.text('OK'));
    await tester.tapAndAnswer(find.text('OK'));
    expect(find.text('A workout cannot end before it starts'), findsOneWidget);
    expect(find.text('Mon 28 Dec, 18:48'), findsOneWidget);
  });

  testWidgets('no overflow with 200% text in both themes, viewing and editing', (tester) async {
    for (final dark in [true, false]) {
      await open(tester, textScale: 2, dark: dark);
      expect(tester.takeException(), isNull);
      await tester.tapAndAnswer(find.text('Edit'));
      expect(tester.takeException(), isNull);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -600));
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.binding.handlePopRoute();
      await tester.answer();
      await tester.binding.handlePopRoute();
      await tester.answer();
    }
  });

  testWidgets('targets are big enough and labelled, viewing and editing', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester);
    for (final edit in [false, true]) {
      if (edit) await tester.tapAndAnswer(find.text('Edit'));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    }
    handle.dispose();
  });
}
