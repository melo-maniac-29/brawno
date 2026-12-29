import 'dart:io';

import 'package:fit_app/app.dart';
import 'package:fit_app/main.dart';
import 'package:fit_app/plans/plan_page.dart';
import 'package:fit_app/plans/plan_row.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/live_page.dart';
import 'package:fit_app/workout/routine_editor.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'live_support.dart';
import 'support.dart';

extension on WidgetTester {
  Future<T> ask<T>(Future<T> Function() call) async => (await runAsync(call)) as T;

  Future<List<String>> names() async => [for (final r in await ask(store.routines)) r.name];
  Future<bool> welcomed() async => (await ask(store.settings)).welcomed;

  /// Lets the core and the assets answer until [finder] is there, then lets a new page settle.
  Future<void> until(Finder finder) async {
    for (var i = 0; i < 20 && finder.evaluate().isEmpty; i++) {
      await answer();
    }
    expect(finder, findsWidgets);
    await answer();
    await pump(const Duration(seconds: 1));
  }

  Future<void> hit(Finder finder) async {
    await ensureVisible(finder);
    await pump();
    await tap(finder);
    await answer();
    await pump(const Duration(seconds: 1));
  }

  Future<void> systemBack() async {
    await binding.handlePopRoute();
    await answer();
    await pump(const Duration(seconds: 1));
  }

  /// Opens the app as a new person finds it.
  Future<void> openApp({double textScale = 1, bool dark = true}) =>
      show(const Shell(), textScale: textScale, dark: dark);

  /// Opens a routine of the plan and goes to the bottom of it, where it can be left out.
  Future<void> openRoutine(String name) async {
    await seeRoutine(name);
    await hit(find.text(name));
    // The buttons are there before the routine has loaded.
    await until(find.widgetWithText(TextField, name));
    await scrollUntilVisible(find.text('Leave out this routine'), 300, scrollable: find.byType(Scrollable).first);
    await pump(const Duration(seconds: 1));
  }

  Future<void> toSetup() => hit(find.text('Start training'));

  /// From the questions to the list of plans that fit them.
  Future<void> toChoices() async {
    await hit(find.text('Show plans'));
    await until(find.byType(PlanRow));
  }

  Future<void> openPlan(String title) async {
    await scrollUntilVisible(find.text(title), 200, scrollable: find.byType(Scrollable).last);
    await hit(find.text(title));
    await until(find.text('Use this plan'));
  }

  /// The first plan offered for the gym, three days.
  Future<void> toPlan() async {
    await toSetup();
    await toChoices();
    await openPlan('Full body');
  }

  /// The routine names on the plan's page, scrolling to each.
  Future<void> seeRoutine(String name) => scrollUntilVisible(find.text(name), 200, scrollable: _planList);
}

Finder get _planList => find.descendant(of: find.byType(PlanPage), matching: find.byType(Scrollable)).first;

MainButton _button(WidgetTester tester, String label) => tester.widget(find.widgetWithText(MainButton, label));

void main() {
  useLiveModel();
  // An asset kept by one test never arrives in the next.
  setUp(rootBundle.clear);

  testWidgets('a new person is welcomed, with gym and 3 days chosen', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.openApp();
    expect(find.text('Know what to lift next, and how'), findsOneWidget);
    expect(find.text('Free. No account. Works without internet.'), findsOneWidget);
    expect(find.bySemanticsLabel('Lat pulldown from behind, back muscles working'), findsOneWidget);
    expect(find.byType(TabNav), findsNothing);

    await tester.toSetup();
    expect(tester.getSemantics(find.text('Gym')), isSemantics(isSelected: true));
    expect(tester.getSemantics(find.text('No equipment')), isSemantics(isSelected: false));
    expect(tester.getSemantics(find.bySemanticsLabel('3 days a week')), isSemantics(isSelected: true));
    expect(tester.getSemantics(find.bySemanticsLabel('1 day a week')), isSemantics(isSelected: false));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    semantics.dispose();
  });

  for (final (textScale, height) in [(1.0, 780.0), (1.0, 640.0), (2.0, 640.0)]) {
    testWidgets('Start training is on screen without scrolling ($textScale, $height)', (tester) async {
      await tester.openApp(textScale: textScale);
      tester.view.physicalSize = Size(360, height);
      await tester.pump();
      expect(tester.getRect(find.widgetWithText(MainButton, 'Start training')).bottom, lessThanOrEqualTo(height));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the unit changes with one tap and is saved', (tester) async {
    await tester.openApp();
    await tester.toSetup();
    expect(find.text('Weights in kg'), findsOneWidget);
    await tester.hit(find.text('Use lb'));
    expect(find.text('Weights in lb'), findsOneWidget);
    expect((await tester.ask(store.settings)).pounds, isTrue);
    expect(await tester.welcomed(), isFalse);
    await tester.hit(find.text('Use kg'));
    expect((await tester.ask(store.settings)).pounds, isFalse);
  });

  testWidgets('using the plan saves it once and lands on the Workout tab with the first routine next', (tester) async {
    await tester.openApp();
    await tester.toPlan();
    for (final name in ['Full body A', 'Full body B', 'Full body C']) {
      await tester.seeRoutine(name);
    }
    expect(await tester.names(), isEmpty);

    // Two taps before anything has been drawn again.
    await tester.tap(find.text('Use this plan'));
    await tester.tap(find.text('Use this plan'), warnIfMissed: false);
    await tester.until(find.byType(TabNav));
    expect(await tester.names(), ['Full body A', 'Full body B', 'Full body C']);
    expect(await tester.welcomed(), isTrue);
    expect(find.text('Next in your plan'), findsOneWidget);
    expect(find.text('Start Full body A'), findsOneWidget);
    expect(find.text('Use this plan'), findsNothing);
  });

  testWidgets('a double tap on the way to a step does not press its button too', (tester) async {
    await tester.openApp();
    await tester.tap(find.text('Start training'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Show plans'), warnIfMissed: false);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Where do you train?'), findsOneWidget);
    expect(find.text('Make my own'), findsNothing);
  });

  testWidgets('routines are changed or left out before anything is saved, and going Back keeps that', (tester) async {
    await tester.openApp();
    await tester.toSetup();
    await tester.hit(find.text('No equipment'));
    await tester.hit(find.bySemanticsLabel('2 days a week'));
    await tester.toChoices();
    await tester.openPlan('Full body');

    await tester.seeRoutine('Full body A');
    await tester.hit(find.text('Full body A'));
    await tester.until(find.widgetWithText(TextField, 'Full body A'));
    await tester.enterText(find.widgetWithText(TextField, 'Full body A'), 'Morning');
    await tester.hit(find.text('Done'));
    await tester.seeRoutine('Morning');

    await tester.openRoutine('Full body B');
    await tester.hit(find.text('Leave out this routine'));
    expect(find.text('Left out. Tap to put it back.'), findsOneWidget);
    expect(await tester.names(), isEmpty);

    await tester.systemBack(); // to the list of plans
    await tester.systemBack(); // to the questions
    expect(tester.widget<Text>(find.text('No equipment')).style!.fontWeight, FontWeight.w700);
    await tester.systemBack(); // to the welcome
    await tester.toSetup();
    await tester.toChoices();
    await tester.openPlan('Full body');
    await tester.seeRoutine('Morning');
    await tester.seeRoutine('Left out. Tap to put it back.');

    await tester.hit(find.text('Use this plan'));
    await tester.until(find.byType(TabNav));
    expect(await tester.names(), ['Morning']);
  });

  testWidgets('with everything left out there is nothing to use', (tester) async {
    await tester.openApp();
    await tester.toSetup();
    await tester.hit(find.bySemanticsLabel('1 day a week'));
    await tester.toChoices();
    expect(find.text('day a week at the gym. Pick a plan.'), findsOneWidget);
    await tester.openPlan('Full body');

    // The plan and its only routine have the same name; the row that changes it is the one below.
    await tester.hit(find.text('Full body').last);
    await tester.until(find.widgetWithText(TextField, 'Full body'));
    await tester.scrollUntilVisible(
      find.text('Leave out this routine'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.hit(find.text('Leave out this routine'));
    expect(_button(tester, 'Use this plan').onPressed, isNull);
    await tester.hit(find.text('Left out. Tap to put it back.'));
    expect(_button(tester, 'Use this plan').onPressed, isNotNull);
  });

  testWidgets('a changed routine without a name is not accepted', (tester) async {
    await tester.openApp();
    await tester.toPlan();
    await tester.seeRoutine('Full body A');
    await tester.hit(find.text('Full body A'));
    await tester.until(find.widgetWithText(TextField, 'Full body A'));
    await tester.enterText(find.widgetWithText(TextField, 'Full body A'), ' ');
    await tester.hit(find.text('Done'));
    expect(find.text('Give the routine a name'), findsOneWidget);
    expect(find.byType(RoutineEditor), findsOneWidget);
  });

  testWidgets('a plan that could not be saved says so and can be tried again', (tester) async {
    Future<void> sql(String command) async {
      final result = await tester.ask(() => Process.run('sqlite3', [storePath, command]));
      expect(result.exitCode, 0, reason: '${result.stderr}');
    }

    await tester.openApp();
    await tester.toPlan();
    await sql("CREATE TRIGGER full BEFORE INSERT ON routines BEGIN SELECT RAISE(ABORT, 'No room left'); END");
    await tester.hit(find.text('Use this plan'));
    expect(find.textContaining('No room left'), findsOneWidget);
    expect(await tester.names(), isEmpty);
    expect(await tester.welcomed(), isFalse);

    await sql('DROP TRIGGER full');
    await tester.hit(find.text('Use this plan'));
    await tester.until(find.byType(TabNav));
    expect(await tester.names(), hasLength(3));
  });

  testWidgets('closing the app midway shows the welcome again, with nothing saved', (tester) async {
    await tester.openApp();
    await tester.toPlan();
    await tester.pumpWidget(const SizedBox());
    await tester.openApp();
    expect(find.text('Start training'), findsOneWidget);
    expect(await tester.names(), isEmpty);
  });

  testWidgets('my own routine: cancelled it stays in the welcome, saved it leaves', (tester) async {
    await tester.openApp();
    await tester.toSetup();
    await tester.hit(find.text('I have my own routine'));
    await tester.until(find.text('Save'));
    await tester.systemBack();
    expect(find.text('Where do you train?'), findsOneWidget);
    expect(await tester.welcomed(), isFalse);

    await tester.hit(find.text('I have my own routine'));
    await tester.until(find.text('Save'));
    await tester.enterText(find.byType(TextField), 'Mine');
    await tester.hit(find.text('Save'));
    await tester.until(find.byType(TabNav));
    expect(await tester.names(), ['Mine']);
    expect(find.text('Start Mine'), findsOneWidget);
    expect(await tester.welcomed(), isTrue);
  });

  testWidgets('Just start opens an empty workout over the Workout tab', (tester) async {
    await tester.openApp();
    await tester.toSetup();
    await tester.tap(find.text('Just start'));
    await tester.tap(find.text('Just start'), warnIfMissed: false);
    await tester.until(find.text('What are you doing first?'));
    expect(find.byType(LivePage), findsOneWidget);
    expect(await tester.welcomed(), isTrue);

    await tester.systemBack();
    expect(find.byType(TabNav), findsOneWidget);
    expect(find.text('Continue Workout'), findsOneWidget);
  });

  testWidgets('deleting every routine does not bring the welcome back', (tester) async {
    await tester.openApp();
    await tester.toPlan();
    await tester.hit(find.text('Use this plan'));
    await tester.until(find.byType(TabNav));
    for (final routine in await tester.ask(store.routines)) {
      await tester.ask(() => store.deleteRoutine(id: routine.id));
    }
    settings.value = settings.value.change(welcomed: false); // as at the next start, before loading
    await tester.ask(reloadSettings);
    await tester.pumpWidget(const SizedBox());
    await tester.openApp();
    expect(find.byType(TabNav), findsOneWidget);
    expect(find.text('Start training'), findsNothing);
  });

  testWidgets('New routine offers a ready plan, which is added after the others', (tester) async {
    await tester.ask(
      () => saveRoutine([
        item(bench, [planned(reps: 8)]),
      ], name: 'Mine'),
    );
    await tester.ask(reloadSettings);
    await tester.openApp();
    await tester.hit(find.bySemanticsLabel('New routine'));
    expect(find.text('Own routine'), findsOneWidget);
    await tester.hit(find.text('Ready plan'));
    await tester.until(find.text('Show plans'));
    for (final hidden in ['Just start', 'I have my own routine', 'Use lb']) {
      expect(find.text(hidden), findsNothing);
    }
    await tester.toChoices();
    await tester.openPlan('Full body');
    await tester.hit(find.text('Use this plan'));
    await tester.until(find.byType(TabNav));
    expect(await tester.names(), ['Mine', 'Full body A', 'Full body B', 'Full body C']);
    expect(find.text('Start Mine'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.bySemanticsLabel('New routine'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.hit(find.bySemanticsLabel('New routine'));
    await tester.hit(find.text('Own routine'));
    expect(find.byType(RoutineEditor), findsOneWidget);
  });

  testWidgets('the plans that fit are a choice, with my own beside them', (tester) async {
    await tester.openApp();
    await tester.toSetup();
    await tester.toChoices();
    expect(find.text('Full body'), findsOneWidget);
    expect(find.text('3 days a week, about 40 min'), findsWidgets);
    await tester.scrollUntilVisible(find.text('Push, pull and legs'), 200, scrollable: find.byType(Scrollable).first);
    expect(await tester.names(), isEmpty);

    // Picking a plan is the main thing here.
    expect(find.widgetWithText(TextAction, 'Make my own'), findsOneWidget);
    expect(find.byType(MainButton), findsNothing);

    await tester.hit(find.text('Make my own'));
    await tester.until(find.text('Save'));
    await tester.enterText(find.byType(TextField), 'Mine');
    await tester.hit(find.text('Save'));
    await tester.until(find.byType(TabNav));
    expect(await tester.names(), ['Mine']);
  });

  testWidgets('with less motion the welcome shows a still picture', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.openApp();
    final picture = find.bySemanticsLabel('Lat pulldown from behind, back muscles working');
    expect(TickerMode.valuesOf(tester.element(find.byType(Image).first)).enabled, isFalse);
    expect(picture, findsOneWidget);
  });

  for (final dark in [true, false]) {
    testWidgets('each step fits a 320 px phone with text at 200% (dark: $dark)', (tester) async {
      await tester.openApp(textScale: 2, dark: dark);
      tester.view.physicalSize = const Size(320, 640);
      await tester.pump();
      await tester.toSetup();
      expect(tester.takeException(), isNull);
      await tester.toChoices();
      expect(tester.takeException(), isNull);
      await tester.openPlan('Full body');
      expect(tester.takeException(), isNull);
      await tester.hit(find.text('Use this plan'));
      await tester.until(find.byType(TabNav));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('days and places are easy to hit on a 320 px phone', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.openApp();
    tester.view.physicalSize = const Size(320, 640);
    await tester.pump();
    await tester.toSetup();
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    semantics.dispose();
  });
}
