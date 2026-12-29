import 'package:fit_app/app.dart';
import 'package:fit_app/src/rust/api/store.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/you/past_workout_page.dart';
import 'package:fit_app/you/workouts_page.dart';
import 'package:fit_app/you/you_tab.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';
import 'you_data.dart';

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

  testWidgets('with no workouts it says where they will show up', (tester) async {
    await tall(tester);
    expect(find.text('December'), findsOneWidget);
    expect(find.text('No workouts yet this month.'), findsOneWidget);
    expect(find.text('Finish a workout and it shows up here.'), findsOneWidget);
    expect(find.text('All workouts'), findsNothing);
    expect(find.text('Settings'), findsOneWidget);
  });

  testWidgets('a workout started at 23:50 belongs to the day it started', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.core(() => finished('Pull', DateTime(2026, 12, 28, 23, 50)));
    await tall(tester);
    expect(day('Monday 28 December, trained: Pull'), findsOneWidget);
    expect(day('Tuesday 29 December, today, no workout'), findsOneWidget);
    expect(find.text('Yesterday, 48 min'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('each side of midnight at a month edge lands in its own month', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.core(() async {
      await finished('Legs', DateTime(2026, 11, 30, 23, 59));
      await finished('Upper', DateTime(2026, 12, 1));
    });
    await tall(tester);
    expect(day('Tuesday 1 December, trained: Upper'), findsOneWidget);
    expect(find.bySemanticsLabel('1 workout so far.'), findsOneWidget);
    await tester.tapAndAnswer(find.byTooltip('Previous month'));
    expect(find.text('November'), findsOneWidget);
    expect(day('Monday 30 November, trained: Legs'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'1 workout in November\.')), findsOneWidget);
    await tester.tapAndAnswer(find.byTooltip('Next month'));
    expect(day('Tuesday 1 December, trained: Upper'), findsOneWidget);
    expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.chevron_right)).onPressed, isNull);
    handle.dispose();
  });

  testWidgets('another year is named', (tester) async {
    await tall(tester, Scaffold(body: YouTab(now: () => DateTime(2027, 1, 3))));
    await tester.tapAndAnswer(find.byTooltip('Previous month'));
    expect(find.text('December 2026'), findsOneWidget);
  });

  testWidgets('the week starts on Monday', (tester) async {
    await tall(tester);
    // 1 December 2026 is a Tuesday, so it sits in the second column; the 7th starts a row.
    final first = tester.getCenter(find.text('1'));
    final monday = tester.getCenter(find.text('7'));
    expect(monday.dy, greaterThan(first.dy));
    expect(monday.dx, lessThan(first.dx));
    expect(tester.getCenter(find.text('6')).dy, first.dy);
  });

  testWidgets('loads again when data changed', (tester) async {
    await tall(tester);
    await tester.core(() => finished('Legs', DateTime(2026, 12, 26, 10)));
    dataChanged.value++;
    await tester.answer();
    expect(find.text('Saturday, 48 min'), findsOneWidget);
  });

  testWidgets('a recent workout opens, and so does the whole list', (tester) async {
    await tester.core(() => finished('Legs', DateTime(2026, 12, 26, 10)));
    await tall(tester);
    await tester.tapAndAnswer(find.text('Saturday, 48 min'));
    expect(find.byType(PastWorkoutPage), findsOneWidget);
    await tester.tapAndAnswer(find.byTooltip('Back'));
    await tester.tapAndAnswer(find.text('All workouts'));
    expect(find.byType(WorkoutsPage), findsOneWidget);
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
    final settings = find.widgetWithText(SlantButton, 'Settings');
    final previous = find.ancestor(of: find.byTooltip('Previous month'), matching: find.bySubtype<ButtonStyleButton>());
    for (final target in [settings, previous.first]) {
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
