import 'package:fit_app/app.dart';
import 'package:fit_app/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  // Past the welcome, which has its own tests.
  setUp(() => settings.value = settings.value.change(welcomed: true));

  testWidgets('three tabs, opening on Workout', (tester) async {
    await tester.pumpWidget(const FitApp());
    final nav = find.byType(TabNav);
    final labels = tester.widgetList<Text>(find.descendant(of: nav, matching: find.byType(Text)));
    expect(labels.map((t) => t.data), ['Workout', 'Library', 'You']);
    final icons = tester.widgetList<Icon>(find.descendant(of: nav, matching: find.byType(Icon)));
    expect(icons.map((i) => i.icon), [Icons.fitness_center, Icons.menu_book_outlined, Icons.person_outline]);
    expect(find.text('Workout'), findsOneWidget); // the tab; the page is headed by the brand
    expect(find.text('brawno'), findsOneWidget);
    expect(find.text('Library'), findsOneWidget);

    await tester.tap(find.text('Library'));
    await tester.pumpAndSettle();
    expect(find.text('Library'), findsNWidgets(2));
    expect(find.text('Workout'), findsOneWidget);
  });

  testWidgets('nothing overflows with text at 200% on a small phone', (tester) async {
    tester.view
      ..physicalSize = const Size(360, 780)
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(const FitApp());
    for (final tab in ['Library', 'You', 'Workout']) {
      await tester.tap(find.descendant(of: find.byType(TabNav), matching: find.text(tab)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    expect(tester.getSize(find.byType(TabNav)).height, greaterThan(64));
  });
}
