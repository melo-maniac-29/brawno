import 'package:fit_app/app.dart';
import 'package:fit_app/src/rust/api/store.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/you/calendar_day.dart';
import 'package:fit_app/you/past_workout_page.dart';
import 'package:fit_app/you/workouts_page.dart';
import 'package:fit_app/you/you_tab.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support.dart';
import '../you_data.dart';

void main() {
  useRealStore();

  final now = DateTime(2026, 12, 29, 9);
  Widget tab() => Scaffold(
    body: SafeArea(child: YouTab(now: () => now)),
  );
  Finder day(String label) => find.bySemanticsLabel(label);

  /// Shows the tab on a screen tall enough for the calendar and what is under it.
  Future<void> tall(WidgetTester tester, [Widget? page]) async {
    await tester.show(page ?? tab());
    tester.view.physicalSize = const Size(360, 2400);
    await tester.answer();
  }

  testWidgets('a workout started at 23:50 belongs to the day it started', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.core(() => finished('Pull', DateTime(2026, 12, 28, 23, 50)));
    await tall(tester);
    expect(day('Monday 28 December, Pull'), findsOneWidget);
    expect(day('Tuesday 29 December, today, no workout'), findsOneWidget);
    expect(find.text('The last one: Pull, yesterday'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('each side of midnight at a month edge lands in its own month', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.core(() async {
      await finished('Legs', DateTime(2026, 11, 30, 23, 59));
      await finished('Upper', DateTime(2026, 12, 1));
    });
    await tall(tester);
    expect(day('Tuesday 1 December, Upper'), findsOneWidget);
    await tester.tapAndAnswer(find.byTooltip('Previous month'));
    expect(find.text('November'), findsOneWidget);
    expect(day('Monday 30 November, Legs'), findsOneWidget);
    await tester.tapAndAnswer(find.byTooltip('Next month'));
    expect(day('Tuesday 1 December, Upper'), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(find.ancestor(of: find.byTooltip('Next month'), matching: find.byType(IconButton)))
          .onPressed,
      isNull,
    );
    handle.dispose();
  });

  testWidgets('another year is named', (tester) async {
    await tester.core(() => finished('Legs', DateTime(2026, 12, 26, 10)));
    await tall(tester, Scaffold(body: YouTab(now: () => DateTime(2027, 1, 3))));
    await tester.tapAndAnswer(find.byTooltip('Previous month'));
    expect(find.text('December 2026'), findsOneWidget);
  });

  testWidgets('the week starts on Monday', (tester) async {
    await tester.core(() => finished('Legs', DateTime(2026, 10, 3, 10)));
    await tall(tester);
    // 1 December 2026 is a Tuesday, so it sits in the second column; the 7th starts a row.
    Finder date(String day) => find.descendant(of: find.byType(CalendarDay), matching: find.text(day));
    final first = tester.getCenter(date('1'));
    final monday = tester.getCenter(date('7'));
    expect(monday.dy, greaterThan(first.dy));
    expect(monday.dx, lessThan(first.dx));
    expect(tester.getCenter(date('6')).dy, first.dy);
  });

  testWidgets('loads again when data changed', (tester) async {
    await tester.core(() => finished('Older', DateTime(2026, 12, 1, 10)));
    await tall(tester);
    await tester.core(() => finished('Legs', DateTime(2026, 12, 26, 10)));
    dataChanged.value++;
    await tester.answer();
    expect(find.text('The last one: Legs, Saturday'), findsOneWidget);
  });

  testWidgets('a tap on a trained day opens the workout, and two on one day show both', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.core(() async {
      await finished('Legs', DateTime(2026, 12, 26, 10));
      await finished('Push', DateTime(2026, 12, 22, 8));
      await finished('Pull', DateTime(2026, 12, 22, 18));
    });
    await tall(tester);
    await tester.tapAndAnswer(day('Saturday 26 December, Legs'));
    expect(find.byType(PastWorkoutPage), findsOneWidget);
    await tester.tapAndAnswer(find.byTooltip('Back'));
    await tester.tapAndAnswer(day('Tuesday 22 December, Push, Pull'));
    expect(find.byType(PastWorkoutPage), findsNothing);
    expect(find.text('Push'), findsOneWidget);
    await tester.tapAndAnswer(find.text('Pull'));
    expect(find.byType(PastWorkoutPage), findsOneWidget);
    await tester.tapAndAnswer(find.byTooltip('Back'));
    await tester.tapAndAnswer(find.text('All workouts'));
    expect(find.byType(WorkoutsPage), findsOneWidget);
    handle.dispose();
  });

  testWidgets('all workouts loads page by page with no repeats or gaps', (tester) async {
    // 45 workouts, with two started at the same moment on each side of the first page's edge.
    await tester.core(() async {
      for (var i = 0; i < 45; i++) {
        final back = i == 20 ? 19 : i;
        await finished('W$i', DateTime(2026, 12, 20, 12).subtract(Duration(days: back)));
      }
    });
    await tester.show(WorkoutsPage(now: () => now));
    final seen = <String>{};
    var months = <String>{};
    for (var i = 0; i < 80; i++) {
      for (final text in tester.widgetList<Text>(find.byType(Text))) {
        final data = text.data ?? '';
        if (RegExp(r'^W\d+$').hasMatch(data)) seen.add(data);
        if (const ['December', 'November'].contains(data)) months.add(data);
      }
      // Never the same workout twice on screen.
      final shown = tester.widgetList<Text>(find.textContaining(RegExp(r'^W\d+$'))).map((t) => t.data);
      expect(shown.toSet().length, shown.length);
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.answer();
    }
    expect(seen.length, 45);
    expect(months, {'December', 'November'});
    expect(await tester.core(() => workouts(limit: 100)), hasLength(45));
  });

  testWidgets('no overflow with 200% text in both themes', (tester) async {
    await tester.core(() async {
      await finished(
        'A very long workout name that goes on and on',
        DateTime(2026, 12, 26, 10),
        exerciseIds: [bench, 'lat-pulldown', 'barbell-squat', 'dumbbell-curl', 'machine-leg-press'],
      );
      await finished('Push', DateTime(2026, 9, 2));
    });
    for (final dark in [true, false]) {
      await tester.show(tab(), textScale: 2, dark: dark);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -900));
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.show(WorkoutsPage(now: () => now), textScale: 2, dark: dark);
      expect(tester.takeException(), isNull);
    }
    await tester.show(tab(), textScale: 2);
    tester.view.physicalSize = const Size(360, 4800);
    await tester.answer();
    final settings = find.widgetWithText(QuietAction, 'Settings');
    Finder arrow(String says) => find.ancestor(of: find.byTooltip(says), matching: find.byType(IconButton));
    for (final target in [settings, arrow('Previous month'), arrow('Next month')]) {
      final size = tester.getSize(target);
      expect(size.height, greaterThanOrEqualTo(48));
      expect(size.width, greaterThanOrEqualTo(48));
    }
  });

  testWidgets('targets are big enough and labelled', (tester) async {
    await tester.core(() => finished('Legs', DateTime(2026, 12, 26, 10)));
    final handle = tester.ensureSemantics();
    for (final page in [tab(), WorkoutsPage(now: () => now)]) {
      await tester.show(page);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    }
    handle.dispose();
  });
}
