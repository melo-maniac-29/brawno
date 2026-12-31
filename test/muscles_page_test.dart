// Muscles this week: a bar for each part of the body, its muscles a tap away, and what is low.
import 'package:fit_app/progress/muscles_page.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' as core;
import 'package:fit_app/week/week.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'progress_data.dart';
import 'support.dart';
import 'you_data.dart';

void main() {
  useRealStore();

  // A Tuesday, in the week of Monday 28 December.
  final now = DateTime(2026, 12, 29, 9);
  Widget page() => MusclesPage(now: () => now);
  Finder said(Pattern label) => find.bySemanticsLabel(label);

  /// A week of bench press on Monday and squats on Thursday, in use.
  Future<void> week() async {
    core.PlannedSet set() => const core.PlannedSet(
      setType: core.SetType.normal,
      target: core.Values(weightGrams: 20000, reps: 10),
      restS: 90,
    );
    core.Routine routine(String name, String exercise) => core.Routine(
      id: 0,
      name: name,
      exercises: [
        core.RoutineExercise(
          section: core.Section.workout,
          exerciseId: exercise,
          notes: '',
          sets: [set(), set(), set()],
          alternatives: const [],
        ),
      ],
    );
    await store.usePlanWeek(
      name: 'Mine',
      routines: [routine('Push', 'dumbbell-bench-press'), routine('Legs', 'barbell-squat')],
      days: [0, null, null, 1, null, null, null],
      week: weekDates(DateTime(2026, 12, 28)),
      todayDate: '2026-12-28',
    );
  }

  testWidgets('sets are grouped as people say it, with the muscles one tap away', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.core(() async {
      await lifted(DateTime(2026, 12, 28, 18), exercise: 'lat-pulldown');
      await lifted(DateTime(2026, 12, 28, 19), exercise: 'machine-seated-cable-row');
      // Sunday belongs to the week before.
      await lifted(DateTime(2026, 12, 27, 23));
    });
    await tester.show(page());
    expect(find.text('Muscles this week'), findsOneWidget);
    for (final label in ['Chest, 0 sets', 'Back, 2 sets', 'Legs, 0 sets', 'Arms, 0 sets', 'Core, 0 sets']) {
      expect(said(label), findsOneWidget);
    }
    expect(
      find.text('Counted since Monday, for the main muscle of each exercise. Tap a part to see its muscles.'),
      findsOneWidget,
    );
    expect(said('Sides of the back, 1 set'), findsNothing);
    await tester.tap(said('Back, 2 sets'));
    await tester.pumpAndSettle();
    expect(said('Sides of the back, 1 set'), findsOneWidget);
    expect(said('Upper back, 1 set'), findsOneWidget);
    await tester.tap(said('Back, 2 sets'));
    await tester.pumpAndSettle();
    expect(said('Sides of the back, 1 set'), findsNothing);
    handle.dispose();
  });

  testWidgets('what is low is said only with a week in use', (tester) async {
    await tester.core(() => lifted(DateTime(2026, 12, 28, 18)));
    await tester.show(page());
    expect(find.textContaining('Not much for'), findsNothing);

    await tester.core(week);
    await tester.show(const SizedBox());
    await tester.show(page());
    expect(find.text('Not much for legs yet. Thursday is Legs.', findRichText: true), findsOneWidget);
  });

  testWidgets('nothing since Monday is one line and no bars', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.core(() => lifted(DateTime(2026, 12, 1)));
    await tester.show(page());
    expect(find.text('Nothing yet since Monday.'), findsOneWidget);
    expect(said(RegExp(r'sets?$')), findsNothing);
    expect(find.textContaining('Counted since'), findsNothing);
    handle.dispose();
  });

  testWidgets('with less motion the muscles are there at once', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final handle = tester.ensureSemantics();
    await tester.core(() => lifted(DateTime(2026, 12, 28, 18), exercise: 'lat-pulldown'));
    await tester.show(page());
    await tester.tap(said('Back, 1 set'));
    await tester.pump();
    expect(said('Sides of the back, 1 set'), findsOneWidget);
    expect(find.byType(AnimatedSize), findsNothing);
    handle.dispose();
  });

  testWidgets('fits 320 x 568 at 200% in both themes, with 48 px targets', (tester) async {
    await tester.core(() => lifted(DateTime(2026, 12, 28, 18), exercise: 'lat-pulldown'));
    await tester.core(week);
    final handle = tester.ensureSemantics();
    for (final dark in [true, false]) {
      await tester.show(page(), textScale: 2, dark: dark);
      tester.view.physicalSize = const Size(320, 568);
      await tester.answer();
      await tester.ensureVisible(said('Back, 1 set'));
      await tester.pump();
      await tester.tap(said('Back, 1 set'));
      await tester.pumpAndSettle();
      for (var i = 0; i < 5; i++) {
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
        await tester.pumpAndSettle();
      }
      await tester.show(const SizedBox());
    }
    handle.dispose();
  });
}
