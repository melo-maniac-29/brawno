import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/you/you_tab.dart';
import 'package:fit_app/plans/plans_tab.dart';
import 'package:fit_app/app.dart';
import 'package:fit_app/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  // Past the welcome, which has its own tests.
  setUp(() => settings.value = settings.value.change(welcomed: true));

  testWidgets('four tabs, opening on Today', (tester) async {
    await tester.pumpWidget(const FitApp());
    final nav = find.byType(TabNav);
    final labels = tester.widgetList<Text>(find.descendant(of: nav, matching: find.byType(Text)));
    expect(labels.map((t) => t.data), ['Today', 'Plans', 'Exercises', 'You']);
    expect(labels.length, HomeTab.values.length);
    expect(homeTab.value, HomeTab.today.index);

    await tester.tap(find.descendant(of: nav, matching: find.text('Plans')));
    await tester.pumpAndSettle();
    expect(homeTab.value, HomeTab.plans.index);
    expect(find.byType(PlansTab), findsOneWidget);
  });

  testWidgets('nothing overflows with text at 200% on a small phone', (tester) async {
    tester.view
      ..physicalSize = const Size(360, 780)
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(const FitApp());
    for (final tab in ['Plans', 'Exercises', 'You', 'Today']) {
      await tester.tap(find.descendant(of: find.byType(TabNav), matching: find.text(tab)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    expect(tester.getSize(find.byType(TabNav)).height, greaterThanOrEqualTo(52));
  });

  testWidgets('Plans has the sign of a list, not of a search', (tester) async {
    await tester.pumpWidget(const FitApp());
    final icons = tester.widgetList<Glyph>(find.descendant(of: find.byType(TabNav), matching: find.byType(Glyph)));
    expect(icons.map((i) => i.glyph), isNot(contains(Glyphs.search)));
    expect(icons.map((i) => i.glyph), contains(Glyphs.plans));
  });

  testWidgets('a tab is built when it is first visited, and kept', (tester) async {
    await tester.pumpWidget(const FitApp());
    expect(find.byType(PlansTab, skipOffstage: false), findsNothing);
    expect(find.byType(YouTab, skipOffstage: false), findsNothing);
    await tester.tap(find.descendant(of: find.byType(TabNav), matching: find.text('Plans')));
    await tester.pump();
    await tester.tap(find.descendant(of: find.byType(TabNav), matching: find.text('Today')));
    await tester.pump();
    expect(find.byType(PlansTab, skipOffstage: false), findsOneWidget);
    expect(find.byType(YouTab, skipOffstage: false), findsNothing);
  });

  testWidgets('the four tab names are one size at 200%', (tester) async {
    tester.view
      ..physicalSize = const Size(320, 640)
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(const FitApp());
    final heights = [
      for (final name in ['Today', 'Plans', 'Exercises', 'You'])
        tester.getRect(find.descendant(of: find.byType(TabNav), matching: find.text(name))).height,
    ];
    for (final height in heights) {
      expect(height, moreOrLessEquals(heights.first, epsilon: 0.5), reason: '$heights');
    }
  });
}
