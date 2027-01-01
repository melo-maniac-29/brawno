import 'dart:io';

import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/main.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' show Routine;
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/week/today_page.dart';
import 'package:fit_app/week/week.dart';
import 'package:fit_app/week/week_page.dart';
import 'package:fit_app/workout/finish_sheet.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/live_page.dart';
import 'package:fit_app/workout/routine_page.dart';
import 'package:fit_app/workout/running_bar.dart';
import 'package:flutter/services.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show Int64List;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fonts.dart';
import '../library_support.dart';
import '../live_support.dart' show clock;
import '../support.dart';
import '../today_support.dart';
import '../week_support.dart';

const _page = Scaffold(body: TodayPage());

/// The list that scrolls on the sheet on top.
Finder get _list => find.byType(Scrollable).last;

void main() {
  useAppFonts();
  useThursday();
  setUp(() {
    rootBundle.clear();
    plans = ShippedPlans();
    homeTab.value = 0;
  });

  testWidgets('a training day names the workout, its parts and weights, and Start starts it', (tester) async {
    final semantics = tester.ensureSemantics();
    final ids = await tester.usualWeek();
    await tester.trained(ids.legs);
    await tester.load(_page);
    expect(find.text('Legs'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^1 exercise, about \d+\smin$')), findsOneWidget);
    expect(find.text('Barbell squat'), findsOneWidget);
    expect(find.text('20 kg'), findsOneWidget);
    expect(dayBars('This week, Monday to do, Tuesday to do, Thursday today, Friday to do'), findsOneWidget);
    expect(find.text('Something else'), findsOneWidget);
    await tester.hit(find.text('Start'));
    expect(find.byType(LivePage), findsOneWidget);
    expect((await tester.core(store.activeWorkout))!.name, 'Legs');
    semantics.dispose();
  });

  testWidgets('a warm-up and a stretch are named with the exercises', (tester) async {
    final id = await tester.wholeHour();
    await tester.core(() => store.setDate(date: dateText(date(3)), routineId: id));
    await tester.trained(id);
    await tester.load(_page);
    expect(find.textContaining(RegExp(r'^Warm-up, 2 exercises, stretch, about \d+\smin$')), findsOneWidget);
    expect(find.text('Barbell squat'), findsNothing, reason: 'the warm-up is not listed');
  });

  testWidgets('a tap on an exercise opens it', (tester) async {
    final ids = await tester.usualWeek();
    await tester.trained(ids.legs);
    await tester.load(_page);
    await tester.hit(find.text('Barbell squat'));
    expect(find.byType(ExercisePage), findsOneWidget);
  });

  testWidgets('the first workout ever says so, and lists its exercises', (tester) async {
    await tester.usualWeek();
    await tester.load(_page);
    expect(find.textContaining(RegExp(r'^About \d+\smin\. Brawno shows you every step\.$')), findsOneWidget);
    expect(find.textContaining('Your first workout'), findsOneWidget, reason: 'said once, over the name');
    expect(find.text('Barbell squat'), findsOneWidget);
    expect(find.text('20 kg'), findsOneWidget);
    expect(find.textContaining('No weights yet'), findsNothing);
    await tester.hit(find.text('See the exercises'));
    expect(find.byType(RoutinePage), findsOneWidget);
  });

  testWidgets('on a narrow phone no half row stands above the button', (tester) async {
    const names = ['barbell-squat', 'lat-pulldown', 'dumbbell-curl', 'dumbbell-bench-press', 'elbow-side-plank'];
    final id = await tester.routine('Legs', [for (final name in names) entry(name)]);
    await tester.core(() => store.setDate(date: dateText(date(3)), routineId: id));
    await tester.load(_page);
    // Where none fits they begin under the fold; where some do, the rest are counted.
    for (final height in [568.0, 720.0]) {
      tester.view.physicalSize = Size(320, height);
      await tester.answer();
      await tester.pump(const Duration(seconds: 1));
      final end = tester.getRect(find.byType(SingleChildScrollView)).bottom;
      final rows = find.descendant(of: find.byType(SingleChildScrollView), matching: find.byType(InkWell));
      for (final row in rows.evaluate()) {
        final box = row.renderObject! as RenderBox;
        final top = box.localToGlobal(Offset.zero).dy, bottom = top + box.size.height;
        expect(top >= end - 0.5 || bottom <= end + 0.5, isTrue, reason: 'a row from $top to $bottom, the edge at $end');
      }
    }
    expect(find.textContaining(RegExp(r'^and \d+ more$')), findsOneWidget);
  });

  testWidgets('"A shorter one today" starts the first four, and is not offered for four', (tester) async {
    const names = ['barbell-squat', 'lat-pulldown', 'dumbbell-curl', 'dumbbell-bench-press', 'elbow-side-plank'];
    final id = await tester.routine('Legs', [for (final name in names) entry(name)]);
    await tester.core(() => store.setDate(date: dateText(date(3)), routineId: id));
    await tester.load(_page);
    await tester.hit(find.text('Something else'));
    expect(find.textContaining(RegExp(r'^Only the first 4 exercises, about \d+\smin$')), findsOneWidget);
    await tester.hit(find.text('A shorter one today'));
    final running = await tester.core(store.activeWorkout);
    expect(running!.exercises, hasLength(4));
  });

  testWidgets('"Something else" has at most four rows, in the order of a bad day', (tester) async {
    const names = ['barbell-squat', 'lat-pulldown', 'dumbbell-curl', 'dumbbell-bench-press', 'elbow-side-plank'];
    final id = await tester.routine('Legs', [for (final name in names) entry(name)]);
    await tester.core(() => store.setDate(date: dateText(date(3)), routineId: id));
    await tester.load(_page);
    await tester.hit(find.text('Something else'));
    final rows = [for (final row in tester.widgetList<ValueRow>(find.byType(ValueRow))) row.name];
    expect(rows, ['A shorter one today', 'A lighter one today', 'Move it to tomorrow', 'Rest today']);
    await tester.hit(find.text('A lighter one today'));
    final running = await tester.core(store.activeWorkout);
    expect(running!.exercises, hasLength(5));
    expect(find.byType(LivePage), findsOneWidget);
  });

  testWidgets('a first workout without weights says one chooses them', (tester) async {
    final id = await tester.routine('Legs', [entry('barbell-squat')]);
    await tester.core(() => store.setDate(date: dateText(date(3)), routineId: id));
    await tester.load(_page);
    expect(find.text('No weights yet. You choose them as you go; too light is fine today.'), findsOneWidget);
  });

  testWidgets('back within three hours of the last set, one is straight in the workout', (tester) async {
    settings.value = settings.value.change(welcomed: true);
    final ids = await tester.usualWeek();
    await tester.core(() => store.startWorkout(routineId: ids.pull, nowMs: clock - 5 * 3600000));
    await tester.core(() async {
      await live.load();
      clock -= 2 * 3600000;
      await live.complete(live.workout!.exercises.first.sets.first.id);
      clock += 2 * 3600000;
    });
    await tester.load(const Shell());
    expect(find.byType(LivePage), findsOneWidget);
  });

  testWidgets('later than that, Today offers to continue or to finish it', (tester) async {
    settings.value = settings.value.change(welcomed: true);
    final ids = await tester.usualWeek();
    await tester.core(() => store.startWorkout(routineId: ids.pull, nowMs: clock - 4 * 3600000));
    await tester.core(live.load);
    await tester.load(const Shell());
    expect(find.byType(LivePage), findsNothing);
    expect(find.text('Keep training'), findsOneWidget);
    // Not "4 h so far": nobody trained all that time.
    // When it started, with the day: "today at 14:00" or "yesterday at 23:00".
    expect(find.textContaining(RegExp(r'Started (today|yesterday) at \d\d:\d\d\.')), findsOneWidget);
    expect(find.textContaining('Nothing since'), findsNothing);
    expect(find.textContaining('so far'), findsNothing);
    await tester.hit(find.text('Finish'));
    expect(find.byType(FinishSheet), findsOneWidget);
  });

  testWidgets('a plan taken while the date was ahead leaves no dates of the app’s behind', (tester) async {
    settings.value = settings.value.change(welcomed: true);
    final ahead = [for (var day = 1; day <= 7; day++) '2027-03-0$day'];
    await tester.core(
      () => store.usePlanWeek(
        name: 'Plan',
        routines: [
          for (final name in ['A', 'B'])
            Routine(
              id: 0,
              name: name,
              exercises: [
                entry(bench, sets: [planned(grams: 20000, reps: 8)]),
              ],
            ),
        ],
        days: [0, 1, null, null, null, null, null],
        week: ahead,
        todayDate: ahead[1],
      ),
    );
    await tester.load(const Shell());
    final week = await tester.core(
      () => store.weekView(dayStartsMs: Int64List.fromList([for (var i = 0; i < 8; i++) i]), dates: ahead, today: 1),
    );
    expect(week[1].routineId, (await tester.core(store.weeks)).single.days[1]);
  });

  testWidgets('a running workout is continued, not started again', (tester) async {
    final ids = await tester.usualWeek();
    await tester.core(() => store.startWorkout(routineId: ids.pull, nowMs: clock - 18 * 60000));
    await tester.load(_page);
    expect(find.text('Pull'), findsOneWidget);
    expect(find.textContaining('You are at set 1 of 2, machine seated cable row. Started at '), findsOneWidget);
    for (final gone in ['Start', 'Something else']) {
      expect(find.text(gone), findsNothing);
    }
    await tester.hit(find.text('Keep training'));
    expect(find.byType(LivePage), findsOneWidget);
  });

  testWidgets('a rest day says so and names the next one', (tester) async {
    final ids = await tester.usualWeek();
    for (final (routine, day) in [(ids.push, 0), (ids.pull, 1), (ids.legs, 3), (ids.push, 4)]) {
      await tester.done(routine, day);
    }
    on(5);
    await tester.load(_page);
    expect(find.text('Rest day'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^Next: Push, on Monday, about \d+\smin\.$')), findsOneWidget);
    expect(find.text('Next, on Monday'), findsOneWidget);
    expect(find.text('Dumbbell press'), findsOneWidget);
    expect(find.byType(BigButton), findsNothing);
    await tester.hit(find.text('Train today anyway'));
    expect(find.text('Start with nothing in it'), findsOneWidget);
  });

  testWidgets('a rest day offers the missed workout, which counts once made up', (tester) async {
    final semantics = tester.ensureSemantics();
    final ids = await tester.usualWeek();
    await tester.trained(ids.legs);
    on(2);
    await tester.load(_page);
    expect(find.text('Rest day'), findsOneWidget);
    // Monday's is the oldest.
    expect(find.textContaining(RegExp(r'^You can still do Monday’s workout: Push, about \d+\smin\.$')), findsOneWidget);
    expect(find.text('Something else'), findsOneWidget);
    await tester.hit(find.text('Do it today'));
    expect((await tester.core(store.activeWorkout))!.name, 'Push');

    await tester.core(store.discardWorkout);
    await tester.done(ids.push, 2);
    await tester.pumpWidget(const SizedBox());
    await tester.load(_page);
    expect(find.text('Done for today'), findsOneWidget, reason: 'the day now has its workout');
    expect(
      dayBars('This week, Monday done, Tuesday to do, Wednesday done, Thursday to do, Friday to do'),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('before the first workout a free day shows the next one, and doing it now moves it', (tester) async {
    final semantics = tester.ensureSemantics();
    final ids = await tester.usualWeek();
    // Wednesday is free; the next workout is Thursday's.
    on(2);
    await tester.load(_page);
    expect(find.text('Rest'), findsNothing);
    expect(find.text('Legs'), findsOneWidget);
    expect(find.text('Your first workout is tomorrow.'), findsOneWidget);
    expect(find.text('Or do it now instead. We show you every step.'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^1 exercise, about \d+\smin$')), findsOneWidget);
    expect(find.text('See the exercises'), findsOneWidget);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    expect(await tester.core(store.activeWorkout), isNull);

    await tester.hit(find.widgetWithText(BigButton, 'Do it now'));
    expect((await tester.core(store.activeWorkout))!.name, 'Legs');
    final week = await tester.core(() => viewWeek(date(2)));
    expect((week[2].routineId, week[2].changed), (ids.legs, true));
    expect((week[3].routineId, week[3].changed), (null, true), reason: 'not the same one twice in two days');
    semantics.dispose();
  });

  testWidgets('the first workout may be next week', (tester) async {
    final ids = await tester.usualWeek();
    // Saturday: the next is Monday's.
    on(5);
    await tester.load(_page);
    expect(find.text('Your first workout is on Monday.'), findsOneWidget);
    await tester.hit(find.widgetWithText(BigButton, 'Do it now'));
    expect((await tester.core(() => viewWeek(date(5))))[5].routineId, ids.push);
    expect((await tester.core(() => viewWeek(date(7))))[0].routineId, isNull);
  });

  testWidgets('moving the first workout here is all or nothing', (tester) async {
    Future<void> sql(String command) async {
      final result = (await tester.runAsync(() => Process.run('sqlite3', [storePath, command])))!;
      expect(result.exitCode, 0, reason: '${result.stderr}');
    }

    await tester.usualWeek();
    on(2);
    await tester.load(_page);
    // The second of the two dates cannot be written.
    await sql(
      'CREATE TRIGGER full BEFORE INSERT ON day_changes WHEN NEW.routine_id IS NULL '
      "BEGIN SELECT RAISE(ABORT, 'No room left'); END",
    );
    await tester.hit(find.widgetWithText(BigButton, 'Do it now'));
    expect(find.textContaining('No room left'), findsOneWidget);
    final week = await tester.core(() => viewWeek(date(2)));
    expect(week.where((d) => d.changed), isEmpty);
    await sql('DROP TRIGGER full');
  });

  testWidgets('after a first day that was skipped it names the next one to come', (tester) async {
    await tester.usualWeek();
    // Monday's was not done; on Wednesday the next is Thursday's.
    on(2);
    await tester.load(_page);
    expect((await tester.core(() => viewWeek(date(2))))[0].missed, isTrue);
    expect(find.text('Your first workout is tomorrow.'), findsOneWidget);
    expect(find.textContaining('Monday'), findsNothing);
    expect(find.textContaining('still open'), findsNothing);
  });

  testWidgets('a finished day says Done and what comes next', (tester) async {
    final ids = await tester.usualWeek();
    await tester.done(ids.legs, 3);
    await tester.load(_page);
    expect(find.text('Done for today'), findsOneWidget);
    expect(find.text('Legs, 45 min. Next: Push, on Friday.'), findsOneWidget);
    expect(find.text('Next, on Friday'), findsOneWidget);
    expect(find.byType(BigButton), findsNothing);
    await tester.hit(find.text('Train something else'));
    expect(find.text('Start with nothing in it'), findsOneWidget);
  });

  testWidgets('after three weeks it welcomes, and after 20 days says nothing', (tester) async {
    final ids = await tester.usualWeek();
    // Thursday 31 December: 11 December is twenty days before.
    await tester.done(ids.legs, -17);
    await tester.load(_page);
    expect(find.textContaining('Good to have you back'), findsNothing);
    expect(find.text('Make today lighter'), findsNothing);
  });

  testWidgets('after a long time the day is lighter, the old weights are one tap, and so is back', (tester) async {
    final ids = await tester.usualWeek();
    await tester.done(ids.legs, -18);
    await tester.load(_page);
    expect(find.text('Good to have you back'), findsOneWidget);
    expect(find.textContaining('After three weeks, start easy: less weight, one set less. Today is'), findsOneWidget);
    expect(find.text('17.5 kg'), findsOneWidget);
    await tester.hit(find.text('Use my old weights'));
    expect(find.textContaining('With your old weights.'), findsOneWidget);
    expect(find.text('20 kg'), findsOneWidget);
    await tester.hit(find.text('Something else'));
    await tester.hit(find.text('A lighter one today'));
    await tester.hit(find.text('Start lighter'));
    final sets = (await tester.core(store.activeWorkout))!.exercises.single.sets;
    expect([for (final s in sets) s.values.weightGrams], [17500, 17500]);
  });

  test('how long one was away is said as it is', () {
    expect([21, 27, 35, 55, 56, 75, 200, 400].map(awayWords), [
      'three weeks',
      'three weeks',
      'five weeks',
      'seven weeks',
      'two months',
      'two months',
      'seven months',
      'a year',
    ]);
  });

  testWidgets('something else changes this date only, and can be undone', (tester) async {
    final ids = await tester.usualWeek();
    await tester.trained(ids.legs);
    await tester.load(_page);
    await tester.hit(find.byType(DayBars));
    await tester.hit(find.text('Thursday'));
    await tester.hit(find.text('Another workout on Thursday'));
    expect(find.text('Only this day changes.'), findsOneWidget);
    expect(find.text('Start with nothing in it'), findsOneWidget);
    await tester.hit(find.text('Pull'));
    await tester.hit(find.text('Put it on Thursday'));
    expect(find.text('Seated row'), findsOneWidget);
    expect(find.text('Only this date is changed.'), findsOneWidget);
    expect((await tester.activeWeek()).days[3], ids.legs);
    await tester.hit(find.text('Undo'));
    expect(find.text('Barbell squat'), findsOneWidget);
    expect(find.text('Only this date is changed.'), findsNothing);
  });

  testWidgets('a one-day workout done again is kept once', (tester) async {
    final ids = await tester.usualWeek();
    await tester.trained(ids.legs);
    await tester.load(_page);
    for (var time = 0; time < 2; time++) {
      await tester.hit(find.byType(DayBars));
      await tester.hit(find.text('Thursday'));
      await tester.hit(find.text('Another workout on Thursday'));
      await tester.until(find.text('Single workouts'));
      await tester.scrollUntilVisible(find.text('Gym once a week, 45\u00a0min'), 200, scrollable: _list);
      await tester.hit(find.text('Gym once a week, 45\u00a0min'));
      await tester.hit(find.text('Start now'));
      expect(find.byType(LivePage), findsOneWidget);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.core(() => live.discard());
      await tester.answer();
    }
    expect(await tester.routineNames(), ['Push', 'Pull', 'Legs', 'Full body at the gym']);
  });

  testWidgets('coming back on another day shows that day', (tester) async {
    final ids = await tester.usualWeek();
    await tester.done(ids.legs, 3);
    await tester.load(_page);
    // Friday, the first day of a new year, in the same week.
    on(4, 1);
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.answer();
    expect(find.text('Push'), findsOneWidget);
    expect(find.text('Start'), findsOneWidget);
  });

  testWidgets('without a week the routines are listed, and a week is made from them', (tester) async {
    final push = await tester.workoutOf('Push', bench);
    final pull = await tester.workoutOf('Pull', row);
    await tester.load(_page);
    expect(find.text('No plan yet'), findsOneWidget);
    expect(find.text('1 exercise'), findsNWidgets(2));
    expect(find.byType(DayBars), findsOneWidget);
    await tester.hit(find.text('Push'));
    expect(find.byType(RoutinePage), findsOneWidget);
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.answer();
    await tester.hit(find.text('Make a plan from these'));
    expect(find.byType(WeekPage), findsOneWidget);
    expect(await tester.core(store.weeks), isEmpty, reason: 'nothing is saved yet');
    // Push moves from Monday to Wednesday before it is saved.
    await tester.hit(find.text('Mon'));
    await tester.hit(find.text('Move it to another day'));
    await tester.hit(find.text('Wednesday'));
    expect(await tester.core(store.weeks), isEmpty);
    await tester.hit(find.text('Use this plan'));
    expect((await tester.activeWeek()).days, [null, null, push, pull, null, null, null]);
  });

  testWidgets('with nothing at all it asks to choose a plan, or train without one', (tester) async {
    await tester.load(_page);
    expect(find.text('No plan yet'), findsOneWidget);
    expect(find.text('A plan tells you what to do on each day, and about how long it takes.'), findsOneWidget);
    await tester.hit(find.text('Choose a plan'));
    expect(homeTab.value, HomeTab.plans.index);
    await tester.hit(find.text('Train without a plan'));
    expect(find.byType(LivePage), findsOneWidget);
    expect((await tester.core(store.activeWorkout))!.exercises, isEmpty);
  });

  testWidgets('what could not be read is said calmly, and tried again', (tester) async {
    // A date the core does not take.
    clock = DateTime(-10, 1, 1).millisecondsSinceEpoch;
    await tester.load(_page);
    expect(find.text('That did not load'), findsOneWidget);
    expect(find.text('Your workouts are safe on this phone. Try once more.'), findsOneWidget);
    on(3);
    await tester.hit(find.text('Try again'));
    expect(find.text('No plan yet'), findsOneWidget);
  });

  testWidgets('a running workout can be gone on with, also when Today could not be read', (tester) async {
    await tester.core(() => live.start(null));
    clock = DateTime(-10, 1, 1).millisecondsSinceEpoch;
    await tester.load(_page);
    expect(find.text('That did not load'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    await tester.hit(find.text('Keep training'));
    expect(find.byType(LivePage), findsOneWidget);
  });

  for (final dark in [true, false]) {
    testWidgets('fits 320 px at 200%, with labelled targets (dark: $dark)', (tester) async {
      final semantics = tester.ensureSemantics();
      final ids = await tester.usualWeek();
      await tester.done(ids.push, -18);
      await tester.load(_page, textScale: 2, dark: dark);
      tester.view.physicalSize = const Size(320, 640);
      await tester.answer();
      expect(tester.takeException(), isNull);
      await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -600));
      await tester.answer();
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      for (final button in [find.byType(BigButton), find.byType(QuietAction), find.byType(DayBars)]) {
        for (final found in button.evaluate()) {
          expect(found.size!.height, greaterThanOrEqualTo(48), reason: '${found.widget}');
        }
      }
      semantics.dispose();
    });
  }

  testWidgets('it is read in the order name, lines, Start, the other choice, list', (tester) async {
    final semantics = tester.ensureSemantics();
    settings.value = settings.value.change(welcomed: true);
    final ids = await tester.usualWeek();
    await tester.trained(ids.legs);
    await tester.load(const Shell());
    final read = [
      for (final node in tester.semantics.simulatedAccessibilityTraversal())
        if (node.label.isNotEmpty) node.label.replaceAll('\n', ', '),
    ];
    final order = ['Legs', 'Start', 'Something else', 'Barbell squat, 2 sets of 8, 20 kg'];
    final at = [for (final words in order) read.indexOf(words)];
    expect(at, everyElement(greaterThanOrEqualTo(0)), reason: '$read');
    expect(at, [...at]..sort(), reason: '$read');
    expect(tester.getSemantics(find.text('Legs')), isSemantics(isHeader: true));
    semantics.dispose();
  });

  testWidgets('an exercise of today is a row of at least 48', (tester) async {
    final ids = await tester.usualWeek();
    await tester.trained(ids.legs);
    await tester.load(_page);
    final row = find.ancestor(of: find.text('Barbell squat'), matching: find.byType(InkWell));
    expect(tester.getSize(row).height, greaterThanOrEqualTo(48));
    expect(find.textContaining(' sets of '), findsWidgets);
  });

  testWidgets('a workout just finished fills its day, at once with reduced motion', (tester) async {
    final ids = await tester.usualWeek();
    await tester.trained(ids.legs);
    await tester.load(_page);
    Animation<double>? filling() => tester.widget<DayBars>(find.byType(DayBars)).filling?.part;
    expect(filling()!.value, 1);
    await tester.done(ids.legs, 3);
    dataChanged.value++;
    // Short turns, so the bar is caught on its way.
    for (var i = 0; i < 200 && filling()!.value == 1; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(filling()!.value, lessThan(1));
    await tester.pump(const Duration(milliseconds: 400));
    expect(filling()!.value, 1);
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pump();
    expect(filling(), isNull);
  });

  testWidgets('the name rises the first time of a day only, and not with reduced motion', (tester) async {
    final ids = await tester.usualWeek();
    await tester.trained(ids.legs);
    TodayPage.risen = null;
    double rises() => tester.widget<Rise>(find.byType(Rise)).duration.inMilliseconds.toDouble();
    await tester.load(_page);
    expect(rises(), 280);
    await tester.pumpWidget(const SizedBox());
    await tester.load(_page);
    expect(rises(), 0);
    on(4);
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(const SizedBox());
    await tester.load(_page);
    expect(rises(), 0);
  });

  testWidgets('another workout done first leaves the day\'s own one to start', (tester) async {
    final ids = await tester.usualWeek();
    await tester.done(ids.push, 3);
    await tester.load(_page);
    expect(find.text('Start'), findsOneWidget);
    expect(find.text('Done today: Push, 2 sets, 45 min.'), findsOneWidget);

    await tester.done(ids.legs, 3);
    await tester.pumpWidget(const SizedBox());
    await tester.load(_page);
    expect(find.text('Done for today'), findsOneWidget);
    expect(find.textContaining('Legs, 45 min.'), findsOneWidget);
    expect(find.text('Start'), findsNothing);
  });

  testWidgets('a date changed after a workout has the new one to start', (tester) async {
    final ids = await tester.usualWeek();
    await tester.done(ids.legs, 3);
    await tester.core(() => store.setDate(date: '2026-12-31', routineId: ids.pull));
    await tester.load(_page);
    expect(find.text('Done today: Legs, 2 sets, 45 min.'), findsOneWidget);
    await tester.hit(find.text('Start'));
    expect((await tester.core(store.activeWorkout))!.name, 'Pull');
  });

  testWidgets('a running workout is not shown twice on Today', (tester) async {
    settings.value = settings.value.change(welcomed: true);
    final ids = await tester.usualWeek();
    await tester.runAsync(() => live.start(ids.pull));
    // Long enough ago that the app does not go straight into it.
    clock += 4 * 3600000;
    await tester.load(const Shell());
    expect(find.text('Keep training'), findsOneWidget);
    expect(find.byType(RunningBar), findsNothing);
    await tester.hit(find.descendant(of: find.byType(TabNav), matching: find.text('You')));
    expect(find.byType(RunningBar), findsOneWidget);
  });

  testWidgets('without a week, a changed date still shows on Today, with a week to pick below', (tester) async {
    final legs = await tester.workoutOf('Legs', 'barbell-squat');
    await tester.core(() => store.setDate(date: dateText(date(3)), routineId: legs));
    await tester.load(_page);
    expect(find.byType(DayBars), findsOneWidget);
    expect(find.text('Start'), findsOneWidget);
    await tester.hit(find.byType(DayBars));
    expect(find.text('Change my plan'), findsNothing);
    await tester.tapAt(const Offset(180, 20));
    await tester.answer();
    expect(find.text('Choose a plan'), findsOneWidget);
    expect(find.text('Make a plan from these'), findsOneWidget);
  });

  testWidgets('a changed date is not offered back once its workout is done', (tester) async {
    final ids = await tester.usualWeek();
    await tester.core(() => store.setDate(date: dateText(date(3)), routineId: ids.pull));
    await tester.done(ids.pull, 3);
    await tester.load(_page);
    expect(find.text('Done for today'), findsOneWidget);
    expect(find.text('Only this date is changed.'), findsNothing);
  });

  testWidgets('at midnight Today turns to the new day, and an open sheet keeps the date it named', (tester) async {
    final ids = await tester.usualWeek();
    clock = DateTime(2026, 12, 31, 23, 59).millisecondsSinceEpoch;
    await tester.load(_page);
    await tester.hit(find.text('See the exercises'));
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.answer();
    expect(find.text('Legs'), findsOneWidget);
    await tester.trained(ids.legs);
    dataChanged.value++;
    await tester.answer();
    await tester.hit(find.byType(DayBars));
    await tester.hit(find.text('Thursday'));
    await tester.hit(find.text('Another workout on Thursday'));
    clock = DateTime(2027, 1, 1, 0, 0, 1).millisecondsSinceEpoch;
    await tester.pump(const Duration(minutes: 2));
    await tester.answer();
    await tester.hit(find.text('Pull'));
    await tester.hit(find.text('Put it on Thursday'));
    expect(find.text('Push'), findsOneWidget);
    expect(find.text('Start'), findsOneWidget);
    final days = await tester.core(() => viewWeek(date(4)));
    expect((days[3].routineId, days[4].changed), (ids.pull, false));
    await tester.pumpWidget(const SizedBox());
  });

  for (final dark in [true, false]) {
    for (final size in const [Size(320, 568), Size(360, 780)]) {
      testWidgets('at $size with large words Start is on the first screen (dark: $dark)', (tester) async {
        settings.value = settings.value.change(welcomed: true);
        final long = await tester.workoutOf('Chest, shoulders and triceps', bench);
        final ids = await tester.usualWeek();
        await tester.trained(ids.legs);
        await tester.load(const Shell(), textScale: 2, dark: dark);
        tester.view.physicalSize = size;
        await tester.answer();
        void seen(String name) {
          expect(find.widgetWithText(Headline, name), findsOneWidget);
          final start = tester.getRect(find.widgetWithText(BigButton, 'Start'));
          expect(start.bottom, lessThanOrEqualTo(tester.getRect(find.byType(TabNav)).top), reason: name);
          expect(tester.takeException(), isNull);
        }

        seen('Legs');
        await tester.core(() => store.setDate(date: dateText(date(3)), routineId: long));
        dataChanged.value++;
        await tester.answer();
        seen('Chest, shoulders and triceps');
      });
    }
  }

  for (final withWeek in [true, false]) {
    testWidgets('on Sunday, a changed Monday is said, is next and can be undone (week: $withWeek)', (tester) async {
      if (withWeek) {
        // Nothing is left open, so the page names what is next.
        final ids = await tester.usualWeek();
        for (final (routine, day) in [(ids.push, 0), (ids.pull, 1), (ids.legs, 3), (ids.push, 4)]) {
          await tester.done(routine, day);
        }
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
        expect(find.textContaining('Next: Full body, on Monday, about '), findsOneWidget);
      }
      await tester.hit(find.text('Undo'));
      expect(find.text(line), findsNothing);
      expect((await tester.core(() => viewWeek(date(7))))[0].changed, isFalse);
      if (withWeek) {
        expect(find.textContaining('Next: Push, on Monday, about '), findsOneWidget);
      }

      // Monday itself offers it.
      await change();
      on(7);
      await tester.pumpWidget(const SizedBox());
      await tester.load(_page);
      expect(find.text('Full body'), findsOneWidget);
      expect(find.text('Start'), findsOneWidget);
      expect(find.text(line), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('without a week the routines stay, and a past change alone changes nothing', (tester) async {
    final legs = await tester.workoutOf('Legs', 'barbell-squat');
    await tester.workoutOf('Push', bench);
    await tester.core(() => store.setDate(date: dateText(date(1)), routineId: legs));
    await tester.load(_page);
    expect(find.byType(DayBars), findsOneWidget);
    expect(find.text('Rest day'), findsNothing);
    expect(find.text('No plan yet'), findsOneWidget);

    await tester.core(() => store.setDate(date: dateText(date(3)), routineId: legs));
    dataChanged.value++;
    await tester.answer();
    expect(find.byType(DayBars), findsOneWidget);
    expect(find.text('Start'), findsOneWidget);
  });
}
