import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/library/exercise_picker.dart';
import 'package:fit_app/library/exercises_page.dart';
import 'package:fit_app/library/new_exercise.dart';
import 'package:fit_app/main.dart';
import 'package:fit_app/workout/routine_editor.dart';
import 'package:fit_app/workout/routine_page.dart';
import 'package:fit_app/week/today_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../library_support.dart';
import '../support.dart';

void main() {
  useRealStore();
  useFakeClips();

  /// Touch targets of at least 48 px with a label, and nothing clipped at 200%.
  Future<void> check(WidgetTester tester, String screen) async {
    expect(tester.takeException(), isNull, reason: screen);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline), reason: screen);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline), reason: screen);
  }

  testWidgets('Exercise search results remain tappable above the keyboard in Shell at 200%', (tester) async {
    final saved = settings.value;
    addTearDown(() => settings.value = saved);
    settings.value = saved.change(welcomed: true);
    await tester.load(const Shell(), textScale: 2);
    tester.view.physicalSize = const Size(320, 700);
    await tester.pump();
    await tester.hit(find.descendant(of: find.byType(TabNav), matching: find.text('Plans')));
    await tester.hit(find.text('Exercises'));
    expect(find.text('New'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'dumbbell bench press');
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.answer();
    await check(tester, 'Exercises with keyboard');
    final result = find.byKey(const ValueKey(bench));
    expect(result.hitTestable(), findsOneWidget);
    expect(find.text('New'), findsNothing);
    await tester.tap(result);
    await tester.answer();
    expect(find.byType(ExercisePage), findsOneWidget);
    tester.view.viewInsets = const FakeViewPadding();
    await tester.hit(find.byTooltip('Back'));
    // Still searching: the title stays away until the search is left.
    expect(find.text('dumbbell bench press'), findsOneWidget);
    expect(find.text('New'), findsNothing);
    await tester.hit(find.byTooltip('Back'));
    expect(find.text('New'), findsOneWidget);
    await tester.hit(find.byTooltip('Back'));
    expect(find.byType(TabNav), findsOneWidget);
  });

  for (final (dark, scale) in [(true, 1.0), (false, 2.0)]) {
    testWidgets('every screen can be used by touch and screen reader at ${scale}x', (tester) async {
      final semantics = tester.ensureSemantics();
      final id = await tester.routine('Upper body with a very long name', [
        entry(bench, sets: [planned(grams: 142500, reps: 8, max: 12)], alternatives: [row]),
        entry(row),
      ]);
      Future<void> show(Widget page) => tester.load(
        Scaffold(body: page),
        textScale: scale,
        dark: dark,
      );

      await show(const TodayPage());
      await check(tester, 'today');
      await show(const ExercisesPage());
      tester.view.physicalSize = const Size(320, 700);
      await tester.pump();
      await check(tester, 'exercises');
      await tester.hit(find.text('More'));
      await check(tester, 'equipment');
      await tester.hit(find.text('Cable'));
      await check(tester, 'filtered');
      await show(const ExercisePage(bench));
      await check(tester, 'exercise');
      await show(const NewExercisePage());
      await check(tester, 'new exercise');
      await show(RoutinePage(id));
      await check(tester, 'routine');
      await show(RoutineEditor(id: id));
      await check(tester, 'editor');
      await tester.scrollUntilVisible(
        find.text('Dumbbell press'),
        100,
        scrollable: find.descendant(of: find.byType(ReorderableListView), matching: find.byType(Scrollable)).first,
      );
      await tester.hit(find.text('Dumbbell press').first);
      await check(tester, 'sets of an exercise');
      await tester.scrollUntilVisible(
        find.text('Make the sets different'),
        100,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.hit(find.text('Make the sets different'));
      await check(tester, 'each set');
      tester.state<NavigatorState>(find.byType(Navigator).first).popUntil((route) => route.isFirst);
      await tester.pumpAndSettle();

      await show(
        Builder(
          builder: (context) => TextButton(onPressed: () => pickExercises(context), child: const Text('open')),
        ),
      );
      await tester.hit(find.text('open'));
      tester.view.physicalSize = const Size(320, 700);
      await tester.pump();
      await check(tester, 'picker');
      // At 200% the body parts fill the first screen.
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('barbell-bench-press')),
        100,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.hit(find.byKey(const ValueKey('barbell-bench-press')));
      await check(tester, 'selected');
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.enterText(find.byType(TextField), 'bench');
      await tester.answer();
      await check(tester, 'searching after selection');
      semantics.dispose();
    });
  }

  testWidgets('the empty Today tab fits large text', (tester) async {
    await tester.load(const Scaffold(body: TodayPage()), textScale: 2, dark: false);
    expect(tester.takeException(), isNull);
  });
}
