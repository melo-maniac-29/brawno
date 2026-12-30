import 'package:fit_app/app.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/week/today_page.dart';
import 'package:fit_app/week/week_page.dart';
import 'package:fit_app/workout/routine_editor.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'library_support.dart';
import 'support.dart';
import 'week_support.dart';

extension on WidgetTester {
  /// Tall enough for the lazy list to keep every day.
  Future<void> openWeek([Widget page = const WeekPage()]) async {
    await load(page);
    view.physicalSize = const Size(360, 1400);
    await answer();
  }
}

void main() {
  useThursday();
  setUp(() {
    rootBundle.clear();
    plans = ShippedPlans();
    homeTab.value = 0;
  });

  testWidgets('a day is moved, made a rest day and filled again', (tester) async {
    final ids = await tester.usualWeek();
    await tester.done(ids.push, 0);
    await tester.openWeek();
    expect(find.text('My week'), findsOneWidget);
    expect(find.textContaining('done'), findsOneWidget);
    expect(find.textContaining('repeats every week'), findsOneWidget);

    await tester.hit(find.text('Thu'));
    await tester.hit(find.text('Move to another day'));
    await tester.hit(find.text('Saturday'));
    expect((await tester.activeWeek()).days, [ids.push, ids.pull, null, null, ids.push, ids.legs, null]);
    expect(find.text('Swapped Thursday and Saturday'), findsOneWidget);

    await tester.hit(find.text('Tue'));
    await tester.hit(find.text('Make it a rest day'));
    expect((await tester.activeWeek()).days[1], isNull);

    await tester.hit(find.text('Tue'));
    expect(find.text('Move to another day'), findsNothing);
    await tester.hit(find.text('Put a workout here'));
    await tester.hit(find.text('Legs').last);
    expect((await tester.activeWeek()).days[1], ids.legs);
  });

  testWidgets('a one-day workout can be put on a day', (tester) async {
    await tester.usualWeek();
    await tester.openWeek();
    await tester.hit(find.text('Wed'));
    await tester.hit(find.text('Put a workout here'));
    await tester.until(find.text('One-day workouts'));
    expect(
      find.textContaining(RegExp(r'^Chest\. 1 exercise, about \d+ min$')),
      findsOneWidget,
      reason: 'a routine of one\'s own says what it trains, as names repeat',
    );
    await tester.scrollUntilVisible(
      find.text('Gym once a week, 45 min'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.hit(find.text('Gym once a week, 45 min'));
    final added = (await tester.core(store.routines)).last;
    expect(added.name, 'Full body at the gym');
    expect((await tester.activeWeek()).days[2], added.id);
  });

  testWidgets('the exercises of a day are changed in the routine editor', (tester) async {
    await tester.usualWeek();
    await tester.openWeek();
    await tester.hit(find.text('Mon'));
    expect(find.text('Changes it on Friday too'), findsOneWidget);
    await tester.hit(find.text('Change the exercises'));
    expect(find.byType(RoutineEditor), findsOneWidget);
  });

  testWidgets('a week is renamed, and deleted only after asking', (tester) async {
    await tester.usualWeek();
    await tester.openWeek();
    await tester.hit(find.widgetWithText(SlantButton, 'Rename'));
    await tester.enterText(find.byType(TextFormField), 'Winter');
    await tester.hit(find.text('Save'));
    expect((await tester.activeWeek()).name, 'Winter');
    expect(find.text('Winter'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Delete'), 200, scrollable: find.byType(Scrollable).first);
    for (final action in ['My weeks', 'Share', 'Delete']) {
      expect(find.widgetWithText(SlantButton, action), findsOneWidget, reason: action);
    }
    await tester.hit(find.text('Delete'));
    expect(find.textContaining('no week until you pick one'), findsOneWidget);
    // Red is for muscles, finished work and errors.
    final answer = tester.widget<TextButton>(find.widgetWithText(TextButton, 'Delete'));
    final colors = tester.element(find.byType(AlertDialog)).colors;
    expect(answer.style!.foregroundColor!.resolve({}), colors.ink);
    await tester.hit(find.text('Cancel'));
    expect(await tester.core(store.weeks), hasLength(1));
    await tester.hit(find.text('Delete'));
    await tester.hit(find.text('Delete').last);
    expect(await tester.core(store.weeks), isEmpty);
    expect(await tester.routineNames(), ['Push', 'Pull', 'Legs']);
  });

  testWidgets('an earlier week is switched back to, after old and new are shown', (tester) async {
    final ids = await tester.usualWeek();
    final old = await tester.core(
      () => store.saveWeek(
        week: Week(id: 0, name: 'Old', days: [null, ids.legs, null, null, null, null, null], active: false),
        todayDate: monday,
      ),
    );
    await tester.openWeek(WeekPage(id: old));
    expect(find.text('Saved week'), findsOneWidget);
    await tester.hit(find.text('Use this week'));
    expect(find.text('Replace your week?'), findsOneWidget);
    expect(find.text('Push'), findsNWidgets(2), reason: 'the old week, Monday and Friday');
    expect(find.text('Mine'), findsOneWidget, reason: 'whose days are on the left');
    await tester.hit(find.text('Not now'));
    expect((await tester.activeWeek()).name, 'Mine');
    await tester.hit(find.text('Use this week'));
    await tester.hit(find.text('Replace my week'));
    expect((await tester.activeWeek()).name, 'Old');
    expect(await tester.core(store.weeks), hasLength(2));
    expect(find.text('Your new week is on. The old one is kept.'), findsOneWidget);
  });

  testWidgets('the whole week and earlier weeks are found on the Plans tab', (tester) async {
    await tester.usualWeek();
    await tester.load(const WeekPage());
    await tester.hit(find.text('Change the whole week'));
    expect((homeTab.value, plansPart.value), (HomeTab.plans.index, PlansPart.week));
    await tester.scrollUntilVisible(find.text('My weeks'), 200, scrollable: find.byType(Scrollable).first);
    await tester.hit(find.text('My weeks'));
    expect((homeTab.value, plansPart.value), (HomeTab.plans.index, PlansPart.mine));
  });

  testWidgets('a new week is saved for later without being used', (tester) async {
    await tester.usualWeek();
    await tester.load(
      const WeekPage(
        draft: Week(id: 0, name: 'Next', days: [1, null, null, null, null, null, null], active: false),
      ),
    );
    await tester.scrollUntilVisible(find.text('Save for later'), 200, scrollable: find.byType(Scrollable).first);
    await tester.hit(find.text('Save for later'));
    final weeks = await tester.core(store.weeks);
    expect([for (final w in weeks) (w.name, w.active)], [('Mine', true), ('Next', false)]);
  });

  for (final dark in [true, false]) {
    testWidgets('fits 320 px at 200%, with labelled 48 dp targets (dark: $dark)', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.usualWeek();
      await tester.load(const WeekPage(), textScale: 2, dark: dark);
      tester.view.physicalSize = const Size(320, 640);
      await tester.answer();
      Future<void> check() async {
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      }

      await check();
      await tester.hit(find.text('Mon'));
      await check();
      semantics.dispose();
    });
  }

  testWidgets('a missed day is as quiet as any planned one', (tester) async {
    await tester.usualWeek();
    await tester.load(const Scaffold(body: TodayPage()));
    final colors = tester.element(find.byType(DayBars2)).colors;
    // Monday was missed, Friday is to come: the same block.
    final blocks = [
      for (final box in tester.widgetList<Container>(
        find.descendant(of: find.byType(DayBars2), matching: find.byType(Container)),
      ))
        (box.decoration! as ShapeDecoration).color,
    ];
    expect(blocks, [colors.planned, colors.planned, colors.ink, colors.planned]);
    await tester.pumpWidget(const SizedBox());
    await tester.openWeek();
    for (final text in tester.widgetList<Text>(find.byType(Text))) {
      expect(text.style?.color, isNot(anyOf(colors.hot, colors.hotText)), reason: text.data);
    }
  });

  testWidgets('deleting the week never flashes a failure', (tester) async {
    await tester.usualWeek();
    await tester.openWeek();
    await tester.scrollUntilVisible(find.text('Delete'), 200, scrollable: find.byType(Scrollable).first);
    await tester.hit(find.text('Delete'));
    await tester.tap(find.text('Delete').last);
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.text('Try again'), findsNothing, reason: 'frame $i');
    }
    await tester.answer();
    expect(await tester.core(store.weeks), isEmpty);
  });
}
