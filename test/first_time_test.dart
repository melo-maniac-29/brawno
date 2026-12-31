import 'dart:convert';
import 'dart:io';

import 'package:fit_app/app.dart';
import 'package:fit_app/main.dart';
import 'package:fit_app/plans/plan_page.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/week/week.dart';
import 'package:fit_app/workout/live_page.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fonts.dart';
import 'live_support.dart';
import 'support.dart';

/// The workouts of the week for those new to the gym.
const _start = ['Full body 1', 'Full body 2', 'Full body 3'];

const _words = 'Walk in.\nKnow what\nto do.';
const _promise = 'A plan that fits you, every exercise shown, your weights remembered.';
const _safety =
    'Stop if something hurts, or if you feel chest pain, feel faint or cannot catch your breath. '
    'Ask a doctor first if you have a health problem.';

/// A large leaning title, which may hold its numbers to their words.
Finder title(String words) => find.byWidgetPredicate((w) => w is Headline && w.text == words);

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
    await pump(const Duration(milliseconds: 200));
    await answer();
    await pump(const Duration(seconds: 1));
  }

  Future<void> systemBack() async {
    await binding.handlePopRoute();
    await answer();
    await pump(const Duration(seconds: 1));
  }

  /// Opens the app as a new person finds it.
  Future<void> openApp({double textScale = 1, bool dark = true, Size size = const Size(360, 780)}) async {
    await show(const Shell(), textScale: textScale, dark: dark);
    view.physicalSize = size;
    await pump();
  }

  Future<void> toQuestions() => hit(find.text('Find my plan'));

  /// Answers the questions and waits for the plan that is offered.
  Future<void> toPlan({String place = 'Gym', int days = 3, String lifted = 'I am new to it'}) async {
    await toQuestions();
    await hit(find.text(place));
    await hit(find.bySemanticsLabel('$days days a week'));
    await hit(find.text('Next'));
    await hit(find.text(lifted));
    await until(find.text('Use this plan'));
  }

  Future<void> reach(Finder finder) async {
    await scrollUntilVisible(finder, 200, scrollable: _planList);
    await pump(const Duration(milliseconds: 300));
  }
}

Finder get _planList => find
    .descendant(
      of: find.byType(PlanPage).last,
      matching: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down),
    )
    .first;

void main() {
  useAppFonts();
  useLiveModel();
  // An asset kept by one test never arrives in the next.
  setUp(() {
    rootBundle.clear();
    plans = ShippedPlans();
  });

  testWidgets('a new person is told what the app does, with one button', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.openApp();
    expect(find.text(_words), findsOneWidget);
    expect(find.bySemanticsLabel('Walk in. Know what to do.'), findsOneWidget);
    expect(find.text(_promise), findsOneWidget);
    expect(find.text('Free. No account.'), findsOneWidget);
    expect(find.text('I used Brawno before'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    expect(find.byType(TabNav), findsNothing);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    semantics.dispose();
  });

  testWidgets('every line of the way to a backup is in the middle, also when it breaks', (tester) async {
    await tester.openApp(textScale: 2, size: const Size(320, 640));
    final words = tester.renderObject<RenderParagraph>(
      find.descendant(of: find.text('I used Brawno before'), matching: find.byType(RichText)),
    );
    final lines = <double, Rect>{};
    for (final box in words.getBoxesForSelection(const TextSelection(baseOffset: 0, extentOffset: 20))) {
      final rect = box.toRect().shift(words.localToGlobal(Offset.zero));
      lines.update(rect.top, (line) => line.expandToInclude(rect), ifAbsent: () => rect);
    }
    expect(lines.length, 2);
    // The space a line breaks at counts to neither side.
    for (final line in lines.values) {
      expect(line.center.dx, moreOrLessEquals(160, epsilon: 8), reason: '$lines');
    }
  });

  for (final (size, font) in [
    (const Size(320, 640), 58.0),
    (const Size(360, 780), 68.0),
    (const Size(412, 900), 80.0),
    (const Size(360, 568), 48.0),
  ]) {
    for (final textScale in [1.0, 2.0]) {
      testWidgets('the words are three lines and as large as the page allows ($size, $textScale)', (tester) async {
        await tester.openApp(textScale: textScale, size: size);
        final words = tester.renderObject<RenderParagraph>(
          find.descendant(of: find.text(_words), matching: find.byType(RichText)),
        );
        expect(words.text.style!.fontSize, font);
        expect(words.textScaler, TextScaler.noScaling);
        expect((words.size.height / (font * 0.95)).round(), 3);
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final (textScale, height) in [(1.0, 780.0), (1.0, 568.0), (2.0, 640.0), (2.0, 568.0)]) {
    testWidgets('Find my plan is on screen without scrolling ($textScale, $height)', (tester) async {
      await tester.openApp(textScale: textScale, size: Size(360, height));
      expect(tester.getRect(find.widgetWithText(BigButton, 'Find my plan')).bottom, lessThanOrEqualTo(height));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('nothing is chosen for you, and an answer stays marked on the way back', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.openApp();
    await tester.toQuestions();
    for (final answer in ['Gym', 'Home, with dumbbells', 'No equipment']) {
      expect(tester.getSemantics(find.text(answer)), isSemantics(isButton: true, isSelected: false));
    }
    await tester.hit(find.text('Gym'));
    for (var days = 2; days <= 6; days++) {
      expect(tester.getSemantics(find.bySemanticsLabel('$days days a week')), isSemantics(isSelected: days == 3));
    }
    expect(find.text('Not sure? Take 3. You can change it later.'), findsOneWidget);
    await tester.hit(find.bySemanticsLabel('4 days a week'));
    await tester.hit(find.text('Next'));
    for (final answer in ['I am new to it', 'Yes, I already lift', 'I want to go gently']) {
      expect(tester.getSemantics(find.text(answer)), isSemantics(isButton: true, isSelected: false));
    }
    await tester.systemBack();
    expect(tester.getSemantics(find.bySemanticsLabel('4 days a week')), isSemantics(isSelected: true));
    await tester.systemBack();
    expect(tester.getSemantics(find.text('Gym')), isSemantics(isSelected: true));
    expect(tester.getSemantics(find.text('No equipment')), isSemantics(isSelected: false));
    await tester.systemBack();
    expect(find.text('Find my plan'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('an answer is lit for a moment before the page goes, and at once with less motion', (tester) async {
    await tester.openApp();
    await tester.toQuestions();
    await tester.tap(find.text('Gym'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('How many days a week?'), findsNothing);
    await tester.pump(const Duration(milliseconds: 40));
    await tester.pump(const Duration(seconds: 1));
    expect(title('How many days a week?'), findsOneWidget);

    await tester.systemBack();
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pump();
    await tester.tap(find.text('Gym'));
    await tester.pump();
    await tester.pump();
    expect(title('How many days a week?'), findsOneWidget);
  });

  testWidgets('the unit changes with one tap and is saved', (tester) async {
    await tester.openApp();
    await tester.toQuestions();
    await tester.hit(find.text('No equipment'));
    expect(find.text('Weights in kg'), findsOneWidget);
    await tester.hit(find.text('Use lb'));
    expect(find.text('Weights in lb'), findsOneWidget);
    expect((await tester.ask(store.settings)).pounds, isTrue);
    expect(await tester.welcomed(), isFalse);
    await tester.hit(find.text('Use kg'));
    expect((await tester.ask(store.settings)).pounds, isFalse);
  });

  testWidgets('using the plan saves it once and lands on Today, without a note', (tester) async {
    await tester.openApp();
    await tester.toPlan();
    expect(title('New to the gym, 3 days'), findsOneWidget);
    expect(find.text('For the gym, 3 days a week, new to weights.'), findsOneWidget);
    expect(find.text('Send it'), findsNothing);
    for (final name in _start) {
      await tester.reach(find.text(name));
    }
    expect(await tester.names(), isEmpty);

    // Two taps before anything has been drawn again.
    await tester.tap(find.text('Use this plan'));
    await tester.tap(find.text('Use this plan'), warnIfMissed: false);
    await tester.until(find.byType(TabNav));
    expect(await tester.names(), _start);
    expect((await tester.ask(store.weeks)).single.active, isTrue);
    expect(await tester.welcomed(), isTrue);
    expect(find.text('Week'), findsOneWidget);
    expect(find.text('Use this plan'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('the third question is asked at every place, in words that fit it', (tester) async {
    await tester.openApp();
    await tester.toQuestions();
    for (final (place, question, yes) in [
      ('Gym', 'Have you lifted before?', 'Yes, I already lift'),
      ('Home, with dumbbells', 'Have you lifted before?', 'Yes, I already lift'),
      ('No equipment', 'Have you trained before?', 'Yes, I already train'),
    ]) {
      await tester.hit(find.text(place));
      await tester.hit(find.bySemanticsLabel('3 days a week'));
      await tester.hit(find.text('Next'));
      expect(title(question), findsOneWidget, reason: place);
      for (final answer in ['I am new to it', yes, 'I want to go gently']) {
        expect(find.text(answer), findsOneWidget, reason: place);
      }
      await tester.systemBack();
      await tester.systemBack();
    }
  });

  testWidgets('someone new with dumbbells gets three days at most, and is told', (tester) async {
    await tester.openApp();
    await tester.toPlan(place: 'Home, with dumbbells', days: 5);
    expect(title('At home with dumbbells, 3 days'), findsOneWidget);
    expect(find.text('You asked for 5 days. For the start, 3 is the most we have.'), findsOneWidget);
  });

  testWidgets('other plans say which are for people who lift, to those who do not', (tester) async {
    await tester.openApp();
    await tester.toPlan();
    await tester.hit(find.text('See other plans'));
    await tester.until(find.text('Make my own'));
    expect(find.textContaining(RegExp(r'^For people who already lift\. \d+ min a day$')), findsOneWidget);
    expect(find.textContaining(RegExp(r'^For people who know the basic lifts\. \d+ min a day$')), findsOneWidget);
    double at(String words) => tester.getTopLeft(find.text(words.replaceFirst(' days', '\u00a0days'))).dy;
    expect(at('Gentle start, 3 days'), lessThan(at('Already lifting, 3 days')));
  });

  testWidgets('a first plan taken on a Tuesday begins with its first workout on Wednesday', (tester) async {
    final semantics = tester.ensureSemantics();
    clock = DateTime(2026, 12, 29, 12).millisecondsSinceEpoch;
    await tester.openApp();
    await tester.toPlan();
    await tester.hit(find.text('Use this plan'));
    await tester.until(find.byType(TabNav));
    await tester.until(find.text('Your first workout is on Wednesday.'));
    // The title keeps its number with a space that does not break.
    expect(find.text('Full body\u00a01'), findsOneWidget);
    // The dates behind it are how the plan began: there is nothing to take back.
    expect(find.text('Undo'), findsNothing);
    expect(find.textContaining('Only this date'), findsNothing);
    // Monday was before the plan: no bar, and nothing in the week.
    expect(find.bySemanticsLabel('This week, Wednesday to do, Friday to do'), findsOneWidget);
    final week = await tester.ask(() => viewWeek(DateTime(2026, 12, 29)));
    final names = {for (final r in await tester.ask(store.routines)) r.id: r.name};
    expect([for (final d in week) names[d.routineId]], [null, null, 'Full body 1', null, 'Full body 2', null, null]);
    expect(week.where((d) => d.missed), isEmpty);
    semantics.dispose();
  });

  testWidgets('I want to go gently leads to the gentle plan for every number of days', (tester) async {
    await tester.openApp();
    await tester.toQuestions();
    await tester.hit(find.text('Gym'));
    for (var days = 2; days <= 6; days++) {
      await tester.hit(find.bySemanticsLabel('$days days a week'));
      await tester.hit(find.text('Next'));
      await tester.hit(find.text('I want to go gently'));
      await tester.until(find.text('Use this plan'));
      expect(title('Gentle start, 3 days'), findsOneWidget, reason: '$days');
      expect(
        find.text(
          days == 3
              ? 'Slow and steady. A chair and a wall are enough, at the gym or at home.'
              : 'You asked for $days days. This plan has 3, with a day of rest in between.',
        ),
        findsOneWidget,
        reason: '$days',
      );
      expect(find.text('Want it gentler?'), findsNothing);
      await tester.systemBack();
      await tester.systemBack();
    }
  });

  testWidgets('a plan names its days, opens one at a time and shows an exercise', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.openApp();
    await tester.toPlan();
    expect(find.text('About 55 min a day'), findsOneWidget);
    expect(find.text('Leg press, chest press, palms-in pulldown and 4 more'), findsOneWidget);
    expect(find.text('Machine horizontal leg press'), findsNothing);
    final monday = find.bySemanticsLabel(RegExp('^Monday, Full body 1, leg press'));
    expect(tester.getSemantics(monday), isSemantics(isButton: true, hasExpandedState: true, isExpanded: false));
    await tester.hit(find.text('Full body 1'));
    await tester.reach(find.text('Machine horizontal leg press'));
    expect(find.text('2 × 10 to 12'), findsWidgets);
    expect(find.text('Warm-up'), findsOneWidget);
    await tester.hit(find.text('Machine horizontal leg press'));
    await tester.until(find.textContaining('Push until almost straight'));
    await tester.systemBack();

    // Another day closes the first.
    await tester.reach(find.text('Full body 2'));
    await tester.hit(find.text('Full body 2'));
    expect(find.text('Machine horizontal leg press'), findsNothing);
    semantics.dispose();
  });

  testWidgets('how to train and the safety line stand under the days', (tester) async {
    await tester.openApp();
    await tester.toPlan();
    await tester.reach(find.text(_safety));
    await tester.reach(find.text('How to train'));
    await tester.reach(find.textContaining('Machines come first'));
    expect(find.textContaining('For your first months'), findsNothing, reason: 'the reason takes its place');
  });

  testWidgets('older or unsteady is one row away, at the gym or at home', (tester) async {
    await tester.openApp();
    await tester.toPlan(place: 'Home, with dumbbells', days: 3);
    await tester.reach(find.text('Want it gentler?'));
    expect(find.text('Gentle start, 3 days, at home'), findsOneWidget);
    await tester.hit(find.text('Want it gentler?'));
    await tester.until(title('Gentle start, 3 days'));
    expect(find.text('Want it gentler?'), findsNothing);
    await tester.hit(find.text('Use this plan'));
    await tester.until(find.byType(TabNav));
    expect((await tester.ask(store.weeks)).single.name, 'Gentle start, 3 days');
  });

  testWidgets('other plans are a choice, with the way back to each question', (tester) async {
    await tester.openApp();
    await tester.toPlan();
    await tester.hit(find.text('See other plans'));
    await tester.until(find.text('At the gym, 3 days a week'));
    for (final other in ['Already lifting, 3 days', 'Glutes and legs, 3 days', 'Gentle start, 3 days']) {
      expect(find.text(other.replaceFirst(' days', '\u00a0days')), findsOneWidget);
    }
    expect(find.textContaining('New to the gym'), findsNothing);
    expect(await tester.names(), isEmpty);

    await tester.hit(find.text('Another number of days'));
    expect(title('How many days a week?'), findsOneWidget);
    await tester.hit(find.bySemanticsLabel('6 days a week'));
    await tester.hit(find.text('Next'));
    await tester.hit(find.text('I am new to it'));
    await tester.until(find.text('Use this plan'));
    expect(title('New to the gym, 4 days'), findsOneWidget);
    expect(find.text('You asked for 6 days. For the start, 4 is the most we have.'), findsOneWidget);

    // What is offered beside it has as many days as it, not as many as were asked for.
    await tester.hit(find.text('See other plans'));
    await tester.until(find.text('At the gym, 4 days a week'));
    expect(find.textContaining('6\u00a0days'), findsNothing);
    await tester.hit(find.text('Another place'));
    expect(title('Where will you train?'), findsOneWidget);
  });

  testWidgets('a plan from the other plans can be used', (tester) async {
    await tester.openApp();
    await tester.toPlan();
    await tester.hit(find.text('See other plans'));
    await tester.until(find.text('Make my own'));
    await tester.hit(find.text('Glutes and legs, 3\u00a0days'));
    await tester.until(title('Glutes and legs, 3 days'));
    expect(find.textContaining('For the gym'), findsNothing);
    await tester.hit(find.text('Use this plan'));
    await tester.until(find.byType(TabNav));
    expect((await tester.ask(store.weeks)).single.name, 'Glutes and legs, 3 days');
  });

  testWidgets('a double tap on an answer goes one step', (tester) async {
    await tester.openApp();
    await tester.toQuestions();
    await tester.tap(find.text('Gym'));
    await tester.tap(find.text('Gym'), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(seconds: 1));
    await tester.systemBack();
    expect(title('Where will you train?'), findsOneWidget);
  });

  testWidgets('back while an answer is lit does not open the next question', (tester) async {
    await tester.openApp();
    await tester.toQuestions();
    await tester.hit(find.text('Gym'));
    await tester.hit(find.text('Next'));
    await tester.tap(find.text('I am new to it'));
    await tester.pump(const Duration(milliseconds: 40));
    await tester.binding.handlePopRoute();
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(title('How many days a week?'), findsOneWidget);
    expect(find.text('Use this plan'), findsNothing);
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

  testWidgets('closing the app midway shows the first screen again, with nothing saved', (tester) async {
    await tester.openApp();
    await tester.toPlan();
    await tester.pumpWidget(const SizedBox());
    await tester.openApp();
    expect(find.text('Find my plan'), findsOneWidget);
    expect(await tester.names(), isEmpty);
  });

  testWidgets('my own plan: cancelled it stays in the welcome, saved it leaves', (tester) async {
    await tester.openApp();
    await tester.toQuestions();
    await tester.hit(find.text('I have my own plan'));
    await tester.until(find.text('Save'));
    await tester.systemBack();
    expect(title('Where will you train?'), findsOneWidget);
    expect(await tester.welcomed(), isFalse);

    await tester.hit(find.text('I have my own plan'));
    await tester.until(find.text('Save'));
    await tester.enterText(find.byType(TextField), 'Mine');
    await tester.hit(find.text('Save'));
    await tester.until(find.byType(TabNav));
    expect(await tester.names(), ['Mine']);
    await tester.until(find.text('Make a plan from these'));
    expect(find.text('Mine'), findsOneWidget);
    expect(await tester.welcomed(), isTrue);
  });

  testWidgets('my own plan is also at the foot of the other plans', (tester) async {
    await tester.openApp();
    await tester.toPlan();
    await tester.hit(find.text('See other plans'));
    await tester.until(find.text('Make my own'));
    await tester.hit(find.text('Make my own'));
    await tester.until(find.text('Save'));
    await tester.enterText(find.byType(TextField), 'Mine');
    await tester.hit(find.text('Save'));
    await tester.until(find.byType(TabNav));
    expect(await tester.names(), ['Mine']);
  });

  testWidgets('Just start opens an empty workout over Today', (tester) async {
    await tester.openApp();
    await tester.toQuestions();
    await tester.tap(find.text('Skip, I know what to do'));
    await tester.tap(find.text('Skip, I know what to do'), warnIfMissed: false);
    await tester.until(find.text('What are you doing first?'));
    expect(find.byType(LivePage), findsOneWidget);
    expect(await tester.welcomed(), isTrue);

    await tester.systemBack();
    expect(find.byType(TabNav), findsOneWidget);
    expect(find.text('Keep training'), findsOneWidget);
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
    expect(find.text('Find my plan'), findsNothing);
  });

  for (final dark in [true, false]) {
    testWidgets('each step fits a 320 px phone with text at 200% (dark: $dark)', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.openApp(textScale: 2, dark: dark, size: const Size(320, 568));
      Future<void> check() async {
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      }

      await check();
      await tester.toQuestions();
      await check();
      await tester.hit(find.text('Gym'));
      await check();
      await tester.hit(find.bySemanticsLabel('6 days a week'));
      await tester.hit(find.text('Next'));
      await check();
      await tester.hit(find.text('I am new to it'));
      await tester.until(find.text('Use this plan'));
      await check();
      await tester.reach(find.text('Full body 1'));
      await tester.hit(find.text('Full body 1'));
      await check();
      await tester.drag(_planList, const Offset(0, -900));
      await tester.pump(const Duration(seconds: 1));
      await check();
      await tester.hit(find.text('See other plans'));
      await tester.until(find.text('Make my own'));
      await check();
      await tester.systemBack();
      await tester.hit(find.text('Use this plan'));
      await tester.until(find.byType(TabNav));
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  }

  testWidgets('a screen reader hears the question, its answers, the foot and the way back', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.openApp();
    await tester.toQuestions();
    final heard = [
      for (final n in tester.semantics.simulatedAccessibilityTraversal())
        if (n.label != '' || n.tooltip != '') n.label == '' ? n.tooltip : n.label,
    ];
    expect(heard, [
      'Where will you train?',
      'Gym\nMachines and weights',
      'Home, with dumbbells\nNo bench needed',
      'No equipment\nA bit of floor is enough',
      'I have my own plan',
      'Skip, I know what to do',
      'Back',
    ]);
    semantics.dispose();
  });

  testWidgets('a screen reader hears a plan from its title down to the other plans', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.openApp(size: const Size(360, 2000));
    await tester.toPlan();
    final heard = [
      for (final n in tester.semantics.simulatedAccessibilityTraversal())
        if (n.label != '') n.label.split('\n').first,
    ];
    final order = [
      'New to the gym, 3 days',
      'For the gym, 3 days a week, new to weights.',
      'About 55 min a day',
      'Monday, Full body 1, leg press, chest press, palms-in pulldown and 4 more, 55 min',
      'Want it gentler?',
      _safety,
      'How to train',
      'Use this plan',
      'See other plans',
    ];
    expect(
      [
        for (final words in heard)
          if (order.contains(words)) words,
      ],
      order,
      reason: '$heard',
    );
    semantics.dispose();
  });

  test('no plan of ours names a doctor: the line on every plan does', () {
    for (final file in Directory('assets/plans').listSync().whereType<File>()) {
      final plan = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      expect(plan['about'], isNot(contains('doctor')), reason: file.path);
    }
  });
}
