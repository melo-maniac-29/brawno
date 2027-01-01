import 'package:fit_app/progress/series.dart' show bound;
import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/src/rust/api/store.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/live_page.dart';
import 'package:fit_app/you/past_workout_page.dart';
import 'package:fit_app/you/workout_edit_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../live_support.dart' show useLiveModel;
import '../support.dart';
import '../you_data.dart';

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

  // The band of the sheet, and over it the pad's own.
  Finder ok() => find.text('OK');
  Finder action(String words) => find.widgetWithText(QuietAction, words);
  Future<List<(int?, int?)>> sets(WidgetTester tester, int id) async => [
    for (final s in (await tester.core(() => workout(id: id))).exercises.first.sets)
      (s.values.weightGrams, s.values.reps),
  ];

  /// From the page of the workout to its correction, or on to one exercise of it.
  Future<void> correct(WidgetTester tester, [String? exercise]) async {
    await tester.tapAndAnswer(action('Fix a mistake'));
    if (exercise != null) await tester.tapAndAnswer(find.widgetWithText(ValueRow, exercise));
  }

  /// Opens the pad of one number of the set sheet and types.
  Future<void> type(WidgetTester tester, String unit, String keys) async {
    await tester.tapAndAnswer(find.bySemanticsLabel(RegExp(' $unit, type a number\$')));
    for (final key in keys.split('')) {
      await tester.tap(find.widgetWithText(FilledButton, key).last);
    }
    await tester.tapAndAnswer(ok().last);
  }

  testWidgets('shows every exercise and set, the time and the notes', (tester) async {
    await open(tester);
    expect(find.text('Pull'), findsOneWidget);
    expect(find.text('Monday 28 December, 18:00 to 18:48'), findsOneWidget);
    expect(find.text(bound('48 min, 1 set')), findsOneWidget);
    expect(find.text('“Felt good”'), findsOneWidget);
    expect(find.text('Dumbbell press'), findsOneWidget);
    expect(find.text('22.5 kg: 10'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Share a picture'), 100);
    expect(find.text('Share a picture'), findsOneWidget);
  });

  testWidgets('a tap on an exercise opens it', (tester) async {
    await open(tester);
    await tester.tapAndAnswer(find.text('Dumbbell press'));
    expect(find.byType(ExercisePage), findsOneWidget);
  });

  testWidgets('a workout that cannot be loaded says so', (tester) async {
    await tester.show(const PastWorkoutPage(id: 99));
    expect(find.text('Try again'), findsOneWidget);
    expect(find.textContaining('AnyhowException'), findsNothing);
    expect(find.textContaining('workout'), findsWidgets);
  });

  testWidgets('do it again starts the same exercises and opens them', (tester) async {
    await open(tester);
    await tester.tapAndAnswer(find.widgetWithText(BigButton, 'Do it again'));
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
    await tester.tapAndAnswer(find.widgetWithText(BigButton, 'Do it again'));
    await tester.answer();
    expect(find.text('A workout is already running. Finish it first.'), findsOneWidget);
    expect((await tester.core(activeWorkout))!.id, other.id);
    expect(find.byType(LivePage), findsOneWidget);
  });

  testWidgets('delete asks first and says what else goes', (tester) async {
    final id = await open(tester);
    await tester.tapAndAnswer(action('Delete'));
    expect(find.text('Delete this workout?'), findsOneWidget);
    expect(find.text('It also goes from your numbers and graphs.'), findsOneWidget);
    await tester.tapAndAnswer(find.text('Keep it'));
    expect((await tester.core(() => workout(id: id))).name, 'Pull');

    final before = dataChanged.value;
    await tester.tapAndAnswer(action('Delete'));
    await tester.tapAndAnswer(find.widgetWithText(BigButton, 'Delete'));
    expect(find.byType(PastWorkoutPage), findsNothing);
    expect(await tester.core(() => workouts(limit: 10)), isEmpty);
    expect(dataChanged.value, before + 1);
  });

  testWidgets('a correction is saved in one go', (tester) async {
    final id = await open(tester);
    await correct(tester);
    await tester.enterText(find.byKey(const ValueKey('name')), 'Back day');
    // The field scrolls itself into view.
    await tester.pumpAndSettle();
    expect(find.text('1 set'), findsOneWidget);
    await tester.tapAndAnswer(find.widgetWithText(ValueRow, 'Dumbbell press'));
    expect(find.text('22.5 kg, 10 times'), findsOneWidget);
    await tester.tapAndAnswer(find.widgetWithText(ValueRow, 'Set 1'));
    await type(tester, 'kilograms', '25.5');
    await type(tester, 'times', '8');
    await tester.tapAndAnswer(ok());
    await tester.tapAndAnswer(action('Add a set'));
    expect(find.text('25.5 kg, 8 times'), findsNWidgets(2), reason: 'a new set copies the one above');
    await tester.tapAndAnswer(find.widgetWithText(ValueRow, 'Set 2'));
    await tester.tapAndAnswer(find.bySemanticsLabel('Fewer times'));
    await tester.tapAndAnswer(find.bySemanticsLabel('More weight'));
    await tester.tapAndAnswer(ok());
    await tester.tapAndAnswer(find.widgetWithText(BigButton, 'Done'));
    expect(find.text('2 sets'), findsOneWidget);

    await tester.tapAndAnswer(find.text('Note'));
    await tester.enterText(find.byType(TextField).last, 'Heavier');
    await tester.tapAndAnswer(find.widgetWithText(BigButton, 'Save').last);
    expect((await tester.core(() => workout(id: id))).name, 'Pull', reason: 'nothing is saved before Save');

    final before = dataChanged.value;
    await tester.tapAndAnswer(find.widgetWithText(BigButton, 'Save'));
    final saved = await tester.core(() => workout(id: id));
    expect(saved.name, 'Back day');
    expect(saved.notes, 'Heavier');
    expect(await sets(tester, id), [(25500, 8), (28000, 7)]);
    expect(saved.startedMs, start.millisecondsSinceEpoch);
    expect(dataChanged.value, before + 1);
    expect(find.text('25.5 kg: 8\n28 kg: 7'), findsOneWidget);
  });

  testWidgets('a set closed without OK keeps its numbers, and a set can be taken out', (tester) async {
    final id = await open(tester);
    await correct(tester, 'Dumbbell press');
    await tester.tapAndAnswer(find.widgetWithText(ValueRow, 'Set 1'));
    await tester.tapAndAnswer(find.bySemanticsLabel('More times'));
    await tester.binding.handlePopRoute();
    await tester.answer();
    expect(find.text('22.5 kg, 10 times'), findsOneWidget);
    await tester.tapAndAnswer(action('Add a set'));
    await tester.tapAndAnswer(action('Take a set out'));
    await tester.tapAndAnswer(find.text('Set 1').last);
    expect(find.widgetWithText(ValueRow, 'Set 1'), findsOneWidget);
    expect(find.widgetWithText(ValueRow, 'Set 2'), findsNothing);
    await tester.tapAndAnswer(find.widgetWithText(BigButton, 'Done'));
    await tester.tapAndAnswer(find.widgetWithText(BigButton, 'Save'));
    expect(await sets(tester, id), [(22500, 10)]);
  });

  testWidgets('each exercise has its own note', (tester) async {
    final id = await open(tester);
    await correct(tester, 'Dumbbell press');
    await tester.tapAndAnswer(find.text('Note'));
    await tester.enterText(find.byType(TextField).last, 'Elbows in');
    await tester.tapAndAnswer(find.widgetWithText(BigButton, 'Save').last);
    await tester.tapAndAnswer(find.widgetWithText(BigButton, 'Done'));
    await tester.tapAndAnswer(find.widgetWithText(BigButton, 'Save'));
    expect((await tester.core(() => workout(id: id))).exercises.single.notes, 'Elbows in');
    expect(find.textContaining('Elbows in'), findsOneWidget);
  });

  testWidgets('a loaded carry takes a weight and a distance in metres', (tester) async {
    final id = await tester.core(() => finished('Carry', start, exerciseIds: ['dumbbell-farmer-carry']));
    await tester.show(WorkoutEditPage(await tester.core(() => workout(id: id))));
    await tester.tapAndAnswer(find.widgetWithText(ValueRow, '1 set'));
    await tester.tapAndAnswer(find.widgetWithText(ValueRow, 'Set 1'));
    await type(tester, 'kilograms', '30');
    await type(tester, 'm', '40');
    await tester.tapAndAnswer(ok());
    await tester.tapAndAnswer(find.widgetWithText(BigButton, 'Done'));
    await tester.tapAndAnswer(find.widgetWithText(BigButton, 'Save'));
    final set = (await tester.core(() => workout(id: id))).exercises.single.sets.single.values;
    expect((set.weightGrams, set.distanceM), (30000, 40));
  });

  testWidgets('a refused save says why and changes nothing', (tester) async {
    final id = await open(tester);
    await correct(tester, 'Dumbbell press');
    await tester.tapAndAnswer(action('Take a set out'));
    await tester.tapAndAnswer(find.text('Set 1').last);
    await tester.tapAndAnswer(find.widgetWithText(BigButton, 'Done'));
    await tester.tapAndAnswer(find.widgetWithText(BigButton, 'Save'));
    expect(find.text('A workout needs at least one set'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget, reason: 'still correcting');
    expect((await tester.core(() => workout(id: id))).exercises, hasLength(1));
  });

  testWidgets('an exercise can be added and another taken out', (tester) async {
    final id = await tester.core(() => finished('Pull', start));
    final before = await tester.core(() => workout(id: id));
    await tester.show(WorkoutEditPage(before, pick: (_) async => ['lat-pulldown']));
    await tester.tapAndAnswer(action('Add an exercise'));
    // It opens at once: its set has no numbers yet.
    expect(find.text('Lat pulldown'), findsOneWidget);
    await tester.tapAndAnswer(find.widgetWithText(ValueRow, 'Set 1'));
    await type(tester, 'kilograms', '40');
    await type(tester, 'times', '12');
    await tester.tapAndAnswer(ok());
    await tester.tapAndAnswer(find.widgetWithText(BigButton, 'Done'));
    await tester.tapAndAnswer(find.widgetWithText(ValueRow, 'Dumbbell press'));
    await tester.tapAndAnswer(action('Take the exercise out'));
    await tester.tapAndAnswer(find.widgetWithText(BigButton, 'Save'));
    final saved = await tester.core(() => workout(id: id));
    expect(saved.exercises.single.exercise.id, 'lat-pulldown');
    expect(saved.exercises.single.sets.single.values, const Values(weightGrams: 40000, reps: 12));
  });

  testWidgets('leaving with changes asks first', (tester) async {
    final id = await open(tester);
    await correct(tester);
    await tester.tapAndAnswer(find.byTooltip('Back'));
    expect(action('Fix a mistake'), findsOneWidget, reason: 'nothing changed, so no question');

    await correct(tester);
    await tester.enterText(find.byKey(const ValueKey('name')), 'Back day');
    await tester.pump();
    await tester.tapAndAnswer(find.byTooltip('Back'));
    expect(find.text('Leave without saving?'), findsOneWidget);
    await tester.tapAndAnswer(find.text('Keep editing'));
    expect(find.text('Back day'), findsOneWidget);

    await tester.binding.handlePopRoute(); // the phone's back button
    await tester.answer();
    await tester.tapAndAnswer(find.widgetWithText(BigButton, 'Leave'));
    expect(action('Fix a mistake'), findsOneWidget);
    expect((await tester.core(() => workout(id: id))).name, 'Pull');
  });

  testWidgets('start and end can be changed; moving the start keeps the length', (tester) async {
    final id = await open(tester);
    await correct(tester);
    await tester.tapAndAnswer(find.text('Started'));
    await tester.tapAndAnswer(find.text('27'));
    await tester.tapAndAnswer(find.text('OK')); // date
    await tester.tapAndAnswer(find.text('OK')); // time
    await tester.tapAndAnswer(find.widgetWithText(BigButton, 'Save'));
    final saved = await tester.core(() => workout(id: id));
    expect(saved.startedMs, DateTime(2026, 12, 27, 18).millisecondsSinceEpoch);
    expect(saved.endedMs, DateTime(2026, 12, 27, 18, 48).millisecondsSinceEpoch);
  });

  testWidgets('an end before the start is refused', (tester) async {
    await open(tester);
    await correct(tester);
    await tester.tapAndAnswer(find.text('Ended'));
    await tester.tapAndAnswer(find.text('27'));
    await tester.tapAndAnswer(find.text('OK'));
    await tester.tapAndAnswer(find.text('OK'));
    expect(find.text('It cannot end before it began.'), findsOneWidget);
    // With the year, once that is over.
    expect(find.text(momentText(DateTime(2026, 12, 28, 18, 48).millisecondsSinceEpoch)), findsOneWidget);
  });

  testWidgets('fits 320 x 568 at 200% in both themes, viewing and correcting', (tester) async {
    for (final dark in [true, false]) {
      await open(tester, textScale: 2, dark: dark);
      tester.view.physicalSize = const Size(320, 568);
      await tester.answer();
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(action('Fix a mistake'), 200, scrollable: find.byType(Scrollable).first);
      await correct(tester);
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.widgetWithText(ValueRow, 'Dumbbell press'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tapAndAnswer(find.widgetWithText(ValueRow, 'Dumbbell press'));
      expect(tester.takeException(), isNull);
      await tester.tapAndAnswer(find.widgetWithText(ValueRow, 'Set 1'));
      expect(tester.takeException(), isNull);
      for (var i = 0; i < 4; i++) {
        await tester.binding.handlePopRoute();
        await tester.answer();
      }
      await tester.show(const SizedBox());
    }
  });

  testWidgets('targets are big enough and labelled, viewing and correcting', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester);
    Future<void> check() async {
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    }

    await check();
    await correct(tester);
    await check();
    await tester.tapAndAnswer(find.widgetWithText(ValueRow, 'Dumbbell press'));
    await check();
    await tester.tapAndAnswer(find.widgetWithText(ValueRow, 'Set 1'));
    await check();
    handle.dispose();
  });
}
