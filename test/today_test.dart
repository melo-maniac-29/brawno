import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/week/week.dart';
import 'package:fit_app/app.dart';
import 'package:fit_app/main.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' show Week;
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/week/today_page.dart';
import 'package:fit_app/week/week_page.dart';
import 'package:fit_app/week/week_strip.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/live_page.dart';
import 'package:fit_app/workout/running_bar.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'library_support.dart';
import 'live_support.dart' show clock;
import 'support.dart';
import 'week_support.dart';

const _page = Scaffold(body: TodayPage());

Finder _day(String says) => find.bySemanticsLabel(says);

/// The list that scrolls on the page or sheet on top.
Finder get _list => find.byType(Scrollable).last;

double _contrast(Color a, Color b) {
  final first = a.computeLuminance() + 0.05, second = b.computeLuminance() + 0.05;
  return first > second ? first / second : second / first;
}

void main() {
  useThursday();
  setUp(() {
    rootBundle.clear();
    plans = ShippedPlans();
    homeTab.value = 0;
  });

  testWidgets('opens on today with its workout, and Start starts it', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.usualWeek();
    await tester.load(_page);
    expect(find.text('Thursday'), findsOneWidget);
    expect(find.text('Edit week'), findsOneWidget);
    expect(find.text('Quads'), findsOneWidget);
    expect(find.textContaining('1 exercise, about'), findsOneWidget);
    expect(find.text('What you will do'), findsOneWidget);
    expect(find.text('2 sets of 8'), findsOneWidget);
    for (final says in ['Monday, Push', 'Tuesday, Pull', 'Wednesday, rest', 'Thursday, Legs', 'Sunday, rest']) {
      expect(_day(says), findsOneWidget, reason: says);
    }
    await tester.hit(find.text('Start Legs'));
    expect(find.byType(LivePage), findsOneWidget);
    expect((await tester.core(store.activeWorkout))!.name, 'Legs');
    semantics.dispose();
  });

  testWidgets('a tap on a day shows it, and starting it asks nothing', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.usualWeek();
    await tester.load(_page);
    await tester.hit(_day('Friday, Push'));
    expect(find.text('Friday'), findsOneWidget);
    expect(find.text('Something else on Friday'), findsOneWidget);
    await tester.hit(find.text('Start Push'));
    expect(find.byType(LivePage), findsOneWidget);
    expect((await tester.core(store.activeWorkout))!.name, 'Push');
    semantics.dispose();
  });

  testWidgets('a running workout is continued, not started again', (tester) async {
    final ids = await tester.usualWeek();
    await tester.core(() => store.startWorkout(routineId: ids.pull, nowMs: 1));
    await tester.load(_page);
    expect(find.text('Continue Pull'), findsOneWidget);
    expect(find.text('0 of 2 sets done'), findsOneWidget);
    for (final gone in ['Start Legs', 'Something else today', 'What you will do']) {
      expect(find.text(gone), findsNothing);
    }
  });

  testWidgets('a rest day points at the next one', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.usualWeek();
    on(5);
    await tester.load(_page);
    expect(find.text('Rest'), findsOneWidget);
    expect(find.text('Muscles grow today.'), findsOneWidget);
    expect(find.text('Train anyway'), findsOneWidget);
    // Saturday: the next workout is Monday's, in the week after.
    expect(find.text('Next, Monday'), findsOneWidget);
    await tester.hit(_day('Wednesday, rest'));
    expect(find.text('Next, Thursday'), findsOneWidget);
    expect(find.text('Train anyway'), findsNothing, reason: 'a day gone by is not planned again');
    await tester.hit(find.text('Legs'));
    expect(find.text('Thursday'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a finished day says so and can be done again', (tester) async {
    final semantics = tester.ensureSemantics();
    final ids = await tester.usualWeek();
    await tester.done(ids.legs, 3);
    await tester.load(_page);
    expect(_day('Thursday, Legs, done'), findsOneWidget);
    expect(find.text('Done today'), findsOneWidget);
    expect(find.text('2 sets, 45 min'), findsOneWidget);
    expect(find.text('Start Legs'), findsNothing);
    await tester.hit(find.text('Do it again'));
    expect(find.byType(LivePage), findsOneWidget);
    expect((await tester.core(store.activeWorkout))!.name, 'Legs');
    semantics.dispose();
  });

  testWidgets('a missed workout is offered when the day has nothing left, and counts once made up', (tester) async {
    final semantics = tester.ensureSemantics();
    final ids = await tester.usualWeek();
    await tester.load(_page);
    expect(find.textContaining('was missed'), findsNothing, reason: 'today still has its own workout');
    await tester.done(ids.legs, 3);
    await tester.pumpWidget(const SizedBox());
    await tester.load(_page);
    // Monday's is the oldest.
    expect(find.text('Push on Monday was missed.'), findsOneWidget);
    await tester.hit(find.text('Do it today'));
    expect((await tester.core(store.activeWorkout))!.name, 'Push');

    await tester.core(store.discardWorkout);
    await tester.done(ids.push, 3);
    await tester.pumpWidget(const SizedBox());
    await tester.load(_page);
    expect(_day('Monday, Push, made up'), findsOneWidget);
    expect(find.text('Pull on Tuesday was missed.'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('something else changes this date only, and can be undone', (tester) async {
    final ids = await tester.usualWeek();
    await tester.load(_page);
    await tester.hit(find.text('Something else today'));
    expect(find.text('Only this day changes.'), findsOneWidget);
    expect(find.text('Empty workout'), findsOneWidget);
    await tester.hit(find.text('Pull'));
    await tester.hit(find.text('Put it on Thursday'));
    expect(find.text('Start Pull'), findsOneWidget);
    expect(find.text('Only this date is changed.'), findsOneWidget);
    expect((await tester.activeWeek()).days[3], ids.legs);
    await tester.hit(find.text('Undo'));
    expect(find.text('Start Legs'), findsOneWidget);
    expect(find.text('Only this date is changed.'), findsNothing);
  });

  testWidgets('a one-day workout done again is kept once', (tester) async {
    await tester.usualWeek();
    await tester.load(_page);
    for (var time = 0; time < 2; time++) {
      await tester.hit(find.text('Something else today'));
      await tester.until(find.text('One-day workouts'));
      await tester.scrollUntilVisible(find.text('Gym once a week, 45 min'), 200, scrollable: _list);
      await tester.hit(find.text('Gym once a week, 45 min'));
      await tester.hit(find.text('Start now'));
      expect(find.byType(LivePage), findsOneWidget);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.core(() => live.discard());
      await tester.answer();
    }
    expect(await tester.routineNames(), ['Push', 'Pull', 'Legs', 'Full body at the gym']);
  });

  testWidgets('coming back on another day shows that day', (tester) async {
    final semantics = tester.ensureSemantics();
    final ids = await tester.usualWeek();
    await tester.done(ids.legs, 3);
    await tester.load(_page);
    await tester.hit(_day('Tuesday, Pull'));
    // Friday, the first day of a new year, in the same week.
    on(4, 1);
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.answer();
    expect(find.text('Friday'), findsOneWidget);
    expect(find.text('Start Push'), findsOneWidget);
    expect(_day('Thursday, Legs, done'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('routines without a week are listed, and a week is made from them', (tester) async {
    final push = await tester.workoutOf('Push', bench);
    final pull = await tester.workoutOf('Pull', row);
    await tester.load(_page);
    expect(find.text('Start'), findsNWidgets(2));
    expect(find.byType(WeekStrip), findsNothing);
    await tester.hit(find.text('Make a week from these'));
    expect(find.byType(WeekPage), findsOneWidget);
    expect(await tester.core(store.weeks), isEmpty, reason: 'nothing is saved yet');
    // Push moves from Monday to Wednesday before it is saved.
    await tester.hit(find.text('Mon'));
    await tester.hit(find.text('Move to another day'));
    await tester.hit(find.text('Wednesday'));
    expect(await tester.core(store.weeks), isEmpty);
    await tester.hit(find.text('Use this week'));
    expect((await tester.activeWeek()).days, [null, null, push, pull, null, null, null]);
  });

  testWidgets('with nothing at all it asks to pick a week, or start empty', (tester) async {
    await tester.load(_page);
    expect(find.textContaining('No week yet'), findsOneWidget);
    await tester.hit(find.text('Pick a week'));
    expect(homeTab.value, HomeTab.plans.index);
    await tester.hit(find.text('Start empty workout'));
    expect(find.byType(LivePage), findsOneWidget);
    expect((await tester.core(store.activeWorkout))!.exercises, isEmpty);
  });

  for (final dark in [true, false]) {
    testWidgets('fits 320 px at 200%, with labelled targets (dark: $dark)', (tester) async {
      final semantics = tester.ensureSemantics();
      final ids = await tester.usualWeek();
      await tester.done(ids.push, 0);
      // Seven days share the width, so 48 dp each needs 360 px.
      await tester.load(_page, dark: dark);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await tester.pumpWidget(const SizedBox());
      await tester.load(_page, textScale: 2, dark: dark);
      tester.view.physicalSize = const Size(320, 640);
      await tester.answer();
      expect(tester.takeException(), isNull);
      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.answer();
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
    });
  }

  testWidgets('another workout done first leaves the day\'s own one to start', (tester) async {
    final semantics = tester.ensureSemantics();
    final ids = await tester.usualWeek();
    await tester.done(ids.push, 3);
    await tester.load(_page);
    expect(find.text('Start Legs'), findsOneWidget);
    expect(find.text('Done today: Push, 2 sets, 45 min.'), findsOneWidget);
    expect(find.text('Do it again'), findsNothing);
    expect(find.textContaining('was missed'), findsNothing);
    expect(_day('Thursday, Legs, done'), findsOneWidget, reason: 'the day still counts');

    await tester.done(ids.legs, 3);
    await tester.pumpWidget(const SizedBox());
    await tester.load(_page);
    expect(find.text('Done today'), findsOneWidget);
    expect(find.text('Legs'), findsOneWidget);
    expect(find.text('Start Legs'), findsNothing);
    semantics.dispose();
  });

  testWidgets('a date changed after a workout has the new one to start', (tester) async {
    final ids = await tester.usualWeek();
    await tester.done(ids.legs, 3);
    await tester.core(() => store.setDate(date: '2026-12-31', routineId: ids.pull));
    await tester.load(_page);
    expect(find.text('Done today: Legs, 2 sets, 45 min.'), findsOneWidget);
    await tester.hit(find.text('Start Pull'));
    expect((await tester.core(store.activeWorkout))!.name, 'Pull');
  });

  testWidgets('a wide machine stands whole inside the margins', (tester) async {
    final press = await tester.workoutOf('Legs', 'machine-leg-press');
    final week = await tester.core(
      () => store.saveWeek(
        week: Week(id: 0, name: 'Mine', days: [null, null, null, press, null, null, null], active: false),
        todayDate: monday,
      ),
    );
    await tester.core(() => store.useWeek(id: week, todayDate: monday));
    for (final size in const [Size(320, 640), Size(360, 780), Size(411, 915)]) {
      await tester.pumpWidget(const SizedBox());
      await tester.load(_page);
      tester.view.physicalSize = size;
      await tester.answer();
      final picture = tester.getRect(find.byType(ExerciseImage).first);
      expect(picture.left, greaterThanOrEqualTo(24), reason: '$size');
      expect(picture.right, lessThanOrEqualTo(size.width - 24), reason: '$size');
      // It moves, so its whole box stays clear of the words.
      final words = tester.getRect(find.textContaining('exercise, about'));
      expect(picture.top, greaterThanOrEqualTo(words.bottom), reason: '$size');
    }
  });

  testWidgets('a long name on a small phone still fits above its picture', (tester) async {
    final day = await tester.workoutOf('Shoulders, upper back and the rest of it', 'machine-leg-press');
    final week = await tester.core(
      () => store.saveWeek(
        week: Week(id: 0, name: 'Mine', days: [null, null, null, day, null, null, null], active: false),
        todayDate: monday,
      ),
    );
    await tester.core(() => store.useWeek(id: week, todayDate: monday));
    await tester.load(_page);
    tester.view.physicalSize = const Size(320, 640);
    await tester.answer();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a running workout is not shown twice on Today', (tester) async {
    settings.value = settings.value.change(welcomed: true);
    final ids = await tester.usualWeek();
    await tester.runAsync(() => live.start(ids.pull));
    await tester.load(const Shell());
    expect(find.text('Continue Pull'), findsOneWidget);
    expect(find.byType(RunningBar), findsNothing);
    await tester.hit(find.descendant(of: find.byType(TabNav), matching: find.text('You')));
    expect(find.byType(RunningBar), findsOneWidget);
  });

  testWidgets('without a week, a changed date still shows on Today, with a week to pick below', (tester) async {
    final legs = await tester.workoutOf('Legs', 'barbell-squat');
    await tester.core(() => store.setDate(date: dateText(date(3)), routineId: legs));
    await tester.load(_page);
    expect(find.byType(WeekStrip), findsOneWidget);
    expect(find.text('Start Legs'), findsOneWidget);
    expect(find.text('Edit week'), findsNothing);
    await tester.scrollUntilVisible(find.text('Make a week from these'), 200, scrollable: _list);
    expect(find.text('Pick a ready week'), findsOneWidget);
  });

  testWidgets('something else on Friday changes Friday and leaves today', (tester) async {
    final ids = await tester.usualWeek();
    await tester.load(_page);
    await tester.hit(_day('Friday, Push'));
    await tester.hit(find.text('Something else on Friday'));
    await tester.hit(find.text('Pull'));
    await tester.hit(find.text('Put it on Friday'));
    final days = await tester.core(() => viewWeek(date(3)));
    expect((days[4].routineId, days[4].changed), (ids.pull, true));
    expect((days[3].routineId, days[3].changed), (ids.legs, false));
  });

  testWidgets('a changed date is not offered back once its workout is done', (tester) async {
    final ids = await tester.usualWeek();
    await tester.core(() => store.setDate(date: dateText(date(3)), routineId: ids.pull));
    await tester.done(ids.pull, 3);
    await tester.load(_page);
    expect(find.textContaining('Done today'), findsOneWidget);
    expect(find.text('Only this date is changed.'), findsNothing);
  });

  testWidgets('at midnight Today turns to the new day, and an open sheet keeps the date it named', (tester) async {
    final ids = await tester.usualWeek();
    clock = DateTime(2026, 12, 31, 23, 59).millisecondsSinceEpoch;
    await tester.load(_page);
    expect(find.text('Thursday'), findsOneWidget);
    await tester.hit(find.text('Something else today'));
    clock = DateTime(2027, 1, 1, 0, 0, 1).millisecondsSinceEpoch;
    await tester.pump(const Duration(minutes: 2));
    await tester.answer();
    await tester.hit(find.text('Pull'));
    await tester.hit(find.text('Put it on Thursday'));
    expect(find.text('Friday'), findsOneWidget);
    expect(find.text('Start Push'), findsOneWidget);
    final days = await tester.core(() => viewWeek(date(4)));
    expect((days[3].routineId, days[4].changed), (ids.pull, false));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('while a workout runs, another day shows its own workout', (tester) async {
    final ids = await tester.usualWeek();
    await tester.runAsync(() => live.start(ids.pull));
    await tester.load(_page);
    expect(find.text('Continue Pull'), findsOneWidget);
    await tester.hit(_day('Friday, Push'));
    expect(find.text('Continue Pull'), findsNothing);
    expect(find.text('What you will do'), findsOneWidget);
    expect(find.byType(RunningBar), findsOneWidget);
    expect(find.byType(MainButton), findsNothing);
    expect(find.text('Something else on Friday'), findsNothing);
    await tester.hit(_day('Thursday, Legs'));
    expect(find.text('Continue Pull'), findsOneWidget);
    expect(find.byType(RunningBar), findsNothing);
  });

  for (final dark in [true, false]) {
    for (final size in const [Size(320, 640), Size(360, 780)]) {
      testWidgets('at $size with large words Start is on the first screen (dark: $dark)', (tester) async {
        settings.value = settings.value.change(welcomed: true);
        final long = await tester.workoutOf('Chest and back at home', bench);
        await tester.usualWeek();
        await tester.load(const Shell(), textScale: 2, dark: dark);
        tester.view.physicalSize = size;
        await tester.answer();
        void seen(String name) {
          expect(find.widgetWithText(BigName, name), findsOneWidget);
          final start = tester.getRect(find.widgetWithText(MainButton, 'Start'));
          expect(start.bottom, lessThanOrEqualTo(tester.getRect(find.byType(TabNav)).top), reason: name);
          expect(tester.takeException(), isNull);
        }

        seen('Legs');
        await tester.core(() => store.setDate(date: dateText(date(3)), routineId: long));
        dataChanged.value++;
        await tester.answer();
        seen('Chest and back at home');
      });
    }

    testWidgets('planned and rest days are told apart at a glance (dark: $dark)', (tester) async {
      await tester.usualWeek();
      await tester.load(_page, dark: dark);
      final colors = tester.element(find.byType(WeekStrip)).colors;
      final blocks = tester.widgetList<DayBlock>(find.byType(DayBlock)).toList();
      // Friday is planned and filled, Wednesday is rest and hollow.
      expect(blocks[2].color, isNull);
      expect(_contrast(blocks[4].color!, colors.bg), greaterThanOrEqualTo(3));
      // And still quiet: nearer the background than the words are.
      expect(_contrast(blocks[4].color!, colors.bg), lessThan(_contrast(colors.ink, colors.bg) / 3));
      // The bars of a plan: training days in ink on the rest days' tile.
      expect(_contrast(colors.ink, colors.up), greaterThanOrEqualTo(3));
    });
  }

  testWidgets('a workout for one muscle does not say the muscle twice', (tester) async {
    final quads = await tester.workoutOf('Quads', 'barbell-squat');
    await tester.core(() => store.setDate(date: dateText(date(3)), routineId: quads));
    await tester.load(_page);
    expect(find.text('Quads'), findsOneWidget);
  });

  for (final withWeek in [true, false]) {
    testWidgets('on Sunday, a changed Monday is said, is next and can be undone (week: $withWeek)', (tester) async {
      if (withWeek) {
        await tester.usualWeek();
      } else {
        await tester.workoutOf('Push', bench);
      }
      final full = await tester.workoutOf('Full body', 'barbell-squat');
      Future<void> change() => tester.core(() => store.setDate(date: dateText(date(7)), routineId: full));
      on(6, 12);
      await change();
      await tester.load(_page);
      const line = 'Monday 4 January: Full body';
      expect(find.text(line), findsOneWidget);
      if (withWeek) {
        await tester.scrollUntilVisible(find.text('Next, Monday'), 200, scrollable: _list);
        expect(find.text('Full body'), findsOneWidget);
        expect(find.text('Push'), findsNothing);
      }
      await tester.hit(find.text('Undo'));
      expect(find.text(line), findsNothing);
      expect((await tester.core(() => viewWeek(date(7))))[0].changed, isFalse);
      if (withWeek) {
        await tester.scrollUntilVisible(find.text('Push'), 200, scrollable: _list);
      }

      // Monday itself offers it.
      await change();
      on(7);
      await tester.pumpWidget(const SizedBox());
      await tester.load(_page);
      expect(find.text('Start Full body'), findsOneWidget);
      expect(find.text(line), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('without a week the routines stay, and a past change alone changes nothing', (tester) async {
    final legs = await tester.workoutOf('Legs', 'barbell-squat');
    await tester.workoutOf('Push', bench);
    await tester.core(() => store.setDate(date: dateText(date(1)), routineId: legs));
    await tester.load(_page);
    expect(find.byType(WeekStrip), findsNothing);
    expect(find.text('Rest'), findsNothing);
    expect(find.text('Start'), findsNWidgets(2));

    await tester.core(() => store.setDate(date: dateText(date(3)), routineId: legs));
    dataChanged.value++;
    await tester.answer();
    expect(find.byType(WeekStrip), findsOneWidget);
    expect(find.text('Start Legs'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('My routines'), 200, scrollable: _list);
    await tester.scrollUntilVisible(find.text('Start empty workout'), 200, scrollable: _list);
    expect(find.text('Push'), findsOneWidget);
  });
}
