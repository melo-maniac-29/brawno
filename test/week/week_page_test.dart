import 'package:fit_app/app.dart';
import 'package:fit_app/plans/find_page.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/week/today_page.dart';
import 'package:fit_app/week/week.dart';
import 'package:fit_app/week/week_page.dart';
import 'package:fit_app/workout/routine_editor.dart';
import 'package:fit_app/workout/routine_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../library_support.dart';
import '../support.dart';
import '../week_support.dart';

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

  testWidgets('a day is moved, made a rest day and filled again, and each is undone', (tester) async {
    final ids = await tester.usualWeek();
    await tester.done(ids.push, 0);
    await tester.openWeek();
    expect(find.text('Mine'), findsOneWidget);
    expect(find.textContaining('done'), findsNothing, reason: 'that is Today\'s work');
    expect(find.text('Every week the same, until you change it.'), findsOneWidget);
    final usual = [ids.push, ids.pull, null, ids.legs, ids.push, null, null];

    Future<void> undo(String note) async {
      expect(find.text(note), findsOneWidget);
      await tester.hit(find.text('Undo'));
      expect((await tester.activeWeek()).days, usual, reason: note);
    }

    await tester.hit(find.text('Thu'));
    expect(find.text('Thursdays'), findsOneWidget);
    await tester.hit(find.text('Move it to another day'));
    expect(find.text('Move Legs to'), findsOneWidget);
    await tester.hit(find.text('Saturday'));
    expect((await tester.activeWeek()).days, [ids.push, ids.pull, null, null, ids.push, ids.legs, null]);
    await undo('Thursday and Saturday changed places');

    await tester.hit(find.text('Tue'));
    await tester.hit(find.text('Rest on Tuesdays'));
    expect((await tester.activeWeek()).days[1], isNull);
    await undo('Tuesday is a rest day now');

    await tester.hit(find.text('Tue'));
    await tester.hit(find.text('Another workout'));
    await tester.hit(find.text('Legs').last);
    expect((await tester.activeWeek()).days[1], ids.legs);
    await undo('Legs is on Tuesdays now');

    // A rest day opens the list at once.
    await tester.hit(find.text('Wed'));
    expect(find.text('Move it to another day'), findsNothing);
    await tester.hit(find.text('Legs').last);
    expect((await tester.activeWeek()).days[2], ids.legs);
    await undo('Legs is on Wednesdays now');

    await tester.hit(find.text('Another name'));
    await tester.enterText(find.byType(TextField), 'Winter');
    await tester.hit(find.text('Save'));
    expect((await tester.activeWeek()).name, 'Winter');
    expect(find.text('Winter'), findsOneWidget);
    expect(find.text('Your plan is called Winter now'), findsOneWidget);
    await tester.hit(find.text('Undo'));
    expect((await tester.activeWeek()).name, 'Mine');
  });

  testWidgets('a single workout can be put on a day', (tester) async {
    await tester.usualWeek();
    await tester.openWeek();
    await tester.hit(find.text('Wed'));
    expect(find.text('Wednesdays'), findsOneWidget);
    await tester.until(find.text('Single workouts'));
    expect(
      find.textContaining(RegExp(r'^Chest\. 1 exercise, about \d+ min$')),
      findsOneWidget,
      reason: 'a workout of one\'s own says what it trains, as names repeat',
    );
    await tester.scrollUntilVisible(
      find.text('Gym once a week, 45\u00a0min'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.hit(find.text('Gym once a week, 45\u00a0min'));
    final added = (await tester.core(store.routines)).last;
    expect(added.name, 'Full body at the gym');
    expect((await tester.activeWeek()).days[2], added.id);
  });

  testWidgets('undoing another workout takes the copy it added out again, and no other', (tester) async {
    final ids = await tester.usualWeek();
    await tester.openWeek();
    await tester.hit(find.text('Wed'));
    await tester.until(find.text('Single workouts'));
    await tester.scrollUntilVisible(
      find.text('Gym once a week, 45\u00a0min'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.hit(find.text('Gym once a week, 45\u00a0min'));
    expect(await tester.routineNames(), ['Push', 'Pull', 'Legs', 'Full body at the gym']);
    await tester.hit(find.text('Undo'));
    expect((await tester.activeWeek()).days[2], isNull);
    expect(await tester.routineNames(), ['Push', 'Pull', 'Legs']);

    // One of the person's own was there before, and stays.
    await tester.hit(find.text('Wed'));
    await tester.hit(find.text('Legs').last);
    expect((await tester.activeWeek()).days[2], ids.legs);
    await tester.hit(find.text('Undo'));
    expect(await tester.routineNames(), ['Push', 'Pull', 'Legs']);
  });

  testWidgets('undoing a move in a first week gives back the order it began in', (tester) async {
    // Taken on a Thursday with nothing trained yet, so the app puts the first workout on Friday.
    await tester.core(() async {
      for (final name in ['A', 'B', 'C']) {
        await store.saveRoutine(
          routine: Routine(id: 0, name: name, exercises: [entry(name == 'A' ? bench : row)]),
        );
      }
      await store.usePlanWeek(
        name: 'First',
        routines: await store.routines(),
        days: [0, null, 1, null, 2, null, null],
        week: [for (var d = 28; d < 32; d++) '2026-12-$d', '2027-01-01', '2027-01-02', '2027-01-03'],
        todayDate: '2026-12-31',
      );
    });
    final names = {for (final r in await tester.core(store.routines)) r.id: r.name};
    Future<String?> friday() async => names[(await tester.core(() => viewWeek(today())))[4].routineId];
    expect(await friday(), 'A');
    await tester.openWeek();
    await tester.hit(find.text('Mon'));
    await tester.hit(find.text('Move it to another day'));
    await tester.hit(find.text('Tuesday'));
    expect(await friday(), isNot('A'));
    await tester.hit(find.text('Undo'));
    expect(await friday(), 'A');
  });

  testWidgets('"Undo" goes when another change takes the day, and stays beside other changes', (tester) async {
    final ids = await tester.usualWeek();
    await tester.openWeek();
    await tester.hit(find.text('Wed'));
    await tester.hit(find.text('Legs').last);
    final week = await tester.activeWeek();
    Future<void> theirs(int day, int? routine) async {
      await tester.core(
        () => store.saveWeek(
          week: Week(id: week.id, name: week.name, days: [...week.days]..[day] = routine, active: true),
          todayDate: '2026-12-31',
        ),
      );
      dataChanged.value++;
      await tester.answer();
    }

    await theirs(6, ids.push);
    expect(find.text('Undo'), findsOneWidget);
    await theirs(2, ids.pull);
    expect(find.text('Undo'), findsNothing);
    expect((await tester.activeWeek()).days[2], ids.pull);
  });

  testWidgets('a change that arrives while a day is open is not overwritten', (tester) async {
    final ids = await tester.usualWeek();
    await tester.openWeek();
    final week = await tester.activeWeek();
    Future<void> theirs(int day, int? routine) async {
      final now = await tester.activeWeek();
      await tester.core(
        () => store.saveWeek(
          week: Week(id: week.id, name: now.name, days: [...now.days]..[day] = routine, active: true),
          todayDate: '2026-12-31',
        ),
      );
    }

    // Another day than the one in hand: both stay, also through Undo.
    await tester.hit(find.text('Mon'));
    await theirs(5, ids.legs);
    await tester.hit(find.text('Rest on Mondays'));
    var days = (await tester.activeWeek()).days;
    expect((days[0], days[5]), (null, ids.legs));
    await tester.hit(find.text('Undo'));
    days = (await tester.activeWeek()).days;
    expect((days[0], days[5]), (ids.push, ids.legs));

    // The same day: theirs stays, and the page says so and shows it.
    await tester.hit(find.text('Tue'));
    await theirs(1, ids.legs);
    await tester.hit(find.text('Rest on Tuesdays'));
    expect((await tester.activeWeek()).days[1], ids.legs);
    expect(find.text('The plan changed meanwhile, so nothing was saved. This is how it is now.'), findsOneWidget);
    expect(find.text('Undo'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('^Tuesday, Legs,')), findsOneWidget);
  });

  testWidgets('a workout of a plan kept for later has its page one tap further', (tester) async {
    final ids = await tester.usualWeek();
    final kept = await tester.core(
      () => store.saveWeek(
        week: Week(id: 0, name: 'Later', days: [ids.push, null, null, null, null, null, null], active: false),
        todayDate: '2026-12-31',
      ),
    );
    await tester.openWeek(WeekPage(id: kept));
    await tester.hit(find.text('Mon'));
    await tester.hit(find.text('See the exercises'));
    expect(find.byType(RoutinePage), findsOneWidget);
  });

  testWidgets('a workout on two days says so before its exercises are changed', (tester) async {
    await tester.usualWeek();
    await tester.openWeek();
    await tester.hit(find.text('Mon'));
    expect(find.text('Also on Fridays'), findsOneWidget);
    await tester.hit(find.text('Change the exercises'));
    expect(find.byType(RoutineEditor), findsOneWidget);
  });

  testWidgets('a plan is deleted only after asking', (tester) async {
    await tester.usualWeek();
    await tester.openWeek();
    for (final action in ['Another name', 'Send it', 'Delete']) {
      expect(find.widgetWithText(QuietAction, action), findsOneWidget, reason: action);
    }
    await tester.hit(find.text('Delete'));
    expect(find.text('Delete this plan?'), findsOneWidget);
    expect(find.text('You have no plan until you choose one. Your workouts and what you did stay.'), findsOneWidget);
    // What takes something away is never the bright button.
    expect(tester.widget<BigButton>(find.widgetWithText(BigButton, 'Delete')).kind, BigKind.second);
    await tester.hit(find.text('Keep it'));
    expect(await tester.core(store.weeks), hasLength(1));
    await tester.hit(find.text('Delete'));
    await tester.hit(find.widgetWithText(BigButton, 'Delete'));
    expect(await tester.core(store.weeks), isEmpty);
    expect(await tester.routineNames(), ['Push', 'Pull', 'Legs']);
  });

  testWidgets('a kept plan is used after being told what starts and what is kept', (tester) async {
    final ids = await tester.usualWeek();
    final old = await tester.core(
      () => store.saveWeek(
        week: Week(id: 0, name: 'Old', days: [null, ids.legs, null, null, null, null, null], active: false),
        todayDate: monday,
      ),
    );
    await tester.openWeek(WeekPage(id: old));
    expect(find.text('Saved for later. You use another plan now.'), findsOneWidget);
    expect(find.text('Find another plan'), findsNothing);
    await tester.hit(find.text('Use this plan'));
    expect(find.text('Change your plan?'), findsOneWidget);
    expect(find.text('“Old” starts today, on Tue.'), findsOneWidget);
    expect(find.text('“Mine” is saved in Plans. What you did stays.'), findsOneWidget);
    await tester.hit(find.text('Not now'));
    expect((await tester.activeWeek()).name, 'Mine');
    await tester.hit(find.text('Use this plan'));
    await tester.hit(find.text('Change it'));
    expect((await tester.activeWeek()).name, 'Old');
    expect(await tester.core(store.weeks), hasLength(2));
    expect(find.text('Your new plan is on. The old one is saved.'), findsOneWidget);
  });

  testWidgets('another plan is found from the plan', (tester) async {
    await tester.usualWeek();
    await tester.openWeek();
    await tester.hit(find.text('Find another plan'));
    expect(find.byType(FindPage), findsOneWidget);
  });

  testWidgets('a plan of one\'s own is kept for later without being used', (tester) async {
    await tester.usualWeek();
    await tester.openWeek(
      const WeekPage(
        draft: Week(id: 0, name: 'Next', days: [1, null, null, null, null, null, null], active: false),
      ),
    );
    await tester.hit(find.text('Save for later'));
    final weeks = await tester.core(store.weeks);
    expect([for (final w in weeks) (w.name, w.active)], [('Mine', true), ('Next', false)]);
  });

  testWidgets('leaving a plan of one\'s own asks only when something is on it', (tester) async {
    await tester.usualWeek();
    await tester.load(
      Builder(
        builder: (context) => TextButton(
          onPressed: () =>
              Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const WeekPage(draft: ownPlan))),
          child: const Text('open'),
        ),
      ),
    );
    tester.view.physicalSize = const Size(360, 1400);
    await tester.hit(find.text('open'));
    expect(find.text('My own plan'), findsOneWidget);
    expect(find.text('Tap a day you want to train, then choose a workout.'), findsOneWidget);
    expect(tester.widget<BigButton>(find.widgetWithText(BigButton, 'Use this plan')).onPressed, isNull);
    await tester.hit(find.byTooltip('Back'));
    expect(find.text('open'), findsOneWidget);

    await tester.hit(find.text('open'));
    await tester.hit(find.text('Mon'));
    await tester.hit(find.text('Legs').last);
    await tester.hit(find.byTooltip('Back'));
    expect(find.text('Leave without saving?'), findsOneWidget);
    await tester.hit(find.text('Go on with it'));
    expect(find.text('Legs'), findsOneWidget);
    await tester.hit(find.byTooltip('Back'));
    await tester.hit(find.text('Leave'));
    expect(find.text('open'), findsOneWidget);
    expect(await tester.core(store.weeks), hasLength(1));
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
      // The larger button leaves less of the list, and the square test letters make the words above taller.
      await tester.scrollUntilVisible(find.text('Mon'), 100, scrollable: find.byType(Scrollable).last);
      await tester.hit(find.text('Mon'));
      await check();
      semantics.dispose();
    });
  }

  testWidgets('a missed day is as quiet as any planned one', (tester) async {
    await tester.usualWeek();
    await tester.load(const Scaffold(body: TodayPage()));
    final colors = tester.element(find.byType(DayBars)).colors;
    // Monday was missed, Friday is to come: their dates look the same.
    TextStyle date(DateTime day) =>
        tester.widget<Text>(find.descendant(of: find.byType(DayBars), matching: find.text('${day.day}'))).style!;
    expect(date(DateTime(2026, 12, 28)), date(DateTime(2027, 1, 1)));
    await tester.pumpWidget(const SizedBox());
    await tester.openWeek();
    for (final text in tester.widgetList<Text>(find.byType(Text))) {
      expect(text.style?.color, isNot(colors.hot), reason: text.data);
    }
  });

  testWidgets('deleting the week never flashes a failure', (tester) async {
    await tester.usualWeek();
    await tester.openWeek();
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
