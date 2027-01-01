import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/you/you_tab.dart';
import 'package:fit_app/plans/plans_tab.dart';
import 'package:fit_app/app.dart';
import 'package:fit_app/main.dart';
import 'package:fit_app/library/exercises_page.dart';
import 'package:fit_app/online/online.dart';
import 'package:flutter_test/flutter_test.dart';

import '../online/fake.dart';
import '../support.dart';

import 'package:material_ui/material_ui.dart';

void main() {
  useRealStore();
  // Past the welcome, which has its own tests.
  setUp(() => settings.value = settings.value.change(welcomed: true));

  List<String?> tabs(WidgetTester tester) => [
    for (final text in tester.widgetList<Text>(find.descendant(of: find.byType(TabNav), matching: find.byType(Text))))
      text.data,
  ];

  /// A phone with an account, until the test ends.
  Future<void> account(WidgetTester tester, {bool adult = true, bool signed = true}) async {
    final service = FakeService()..signsIn(adult: adult);
    online = signed ? await signedIn(service, adult: adult) : await signedInOnce(service);
    addTearDown(() => online = null);
  }

  testWidgets('without online features there are three tabs, opening on Today', (tester) async {
    await tester.pumpWidget(const FitApp());
    expect(tabs(tester), ['Today', 'Plans', 'You']);
    expect(homeTab.value, HomeTab.today.index);

    await tester.tap(find.descendant(of: find.byType(TabNav), matching: find.text('Plans')));
    await tester.pumpAndSettle();
    expect(homeTab.value, HomeTab.plans.index);
    expect(find.byType(PlansTab), findsOneWidget);
  });

  testWidgets('with online features Friends has a tab, which leads to signing in', (tester) async {
    await account(tester, signed: false);
    await tester.pumpWidget(const FitApp());
    expect(tabs(tester), ['Today', 'Plans', 'Friends', 'You']);
    await tester.tap(find.descendant(of: find.byType(TabNav), matching: find.text('Friends')));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(BigButton, 'Sign in'), findsOneWidget);
    expect(find.descendant(of: find.byType(Band), matching: find.text('Sign in')), findsOneWidget);
  });

  testWidgets('under 18 there is no Friends tab, and no locked one', (tester) async {
    await account(tester, adult: false);
    await tester.pumpWidget(const FitApp());
    expect(tabs(tester), ['Today', 'Plans', 'You']);
  });

  testWidgets('the exercises open from Plans, with the way back', (tester) async {
    await tester.pumpWidget(const FitApp());
    await tester.tap(find.descendant(of: find.byType(TabNav), matching: find.text('Plans')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(QuietAction, 'Exercises'));
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.byType(ExercisesPage), findsOneWidget);
    expect(find.byType(TabNav), findsNothing);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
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
    for (final tab in ['Plans', 'You', 'Today']) {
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
    await account(tester, signed: false);
    tester.view
      ..physicalSize = const Size(320, 640)
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(const FitApp());
    final heights = [
      for (final name in ['Today', 'Plans', 'Friends', 'You'])
        tester.getRect(find.descendant(of: find.byType(TabNav), matching: find.text(name))).height,
    ];
    for (final height in heights) {
      expect(height, moreOrLessEquals(heights.first, epsilon: 0.5), reason: '$heights');
    }
  });
}
