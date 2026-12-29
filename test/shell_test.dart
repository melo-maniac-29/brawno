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
    expect(find.text('Whole week'), findsOneWidget);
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
    expect(tester.getSize(find.byType(TabNav)).height, greaterThan(64));
  });

  testWidgets('Plans has the sign of a list, not of a search', (tester) async {
    await tester.pumpWidget(const FitApp());
    final icons = tester.widgetList<Icon>(find.descendant(of: find.byType(TabNav), matching: find.byType(Icon)));
    expect(icons.map((i) => i.icon), isNot(contains(Icons.search)));
    expect(icons.map((i) => i.icon), contains(Icons.list_alt_outlined));
  });
}
