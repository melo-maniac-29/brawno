// The awkward cases of the sentences about training. Every answer here is worked out by hand.
import 'package:fit_app/app.dart';
import 'package:fit_app/progress/bests_page.dart';
import 'package:fit_app/progress/going.dart';
import 'package:fit_app/progress/history_page.dart';
import 'package:fit_app/progress/series.dart';
import 'package:fit_app/progress/look_back.dart';
import 'package:fit_app/progress/muscles_page.dart';
import 'package:fit_app/progress/stuck.dart';
import 'package:fit_app/progress/you_sections.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' as core;
import 'package:fit_app/workout/done_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../progress_data.dart';
import '../support.dart';
import '../you_data.dart';

void main() {
  useRealStore();
  final initial = settings.value;
  setUp(() => settings.value = initial);
  // A Tuesday.
  final now = DateTime(2026, 12, 29, 9);
  DateTime clock() => now;
  Widget part(Widget child) => Material(child: ListView(children: [child]));

  Future<int> squat(DateTime day, [int grams = 40000]) => lifted(day, exercise: 'barbell-squat', grams: grams, reps: 8);

  Future<void> find_(WidgetTester tester, String words) =>
      tester.scrollUntilVisible(find.text(words), 150, scrollable: find.byType(Scrollable).first);

  testWidgets('parts with nothing are all named, and no one of them as the least', (tester) async {
    await tester.core(() async {
      for (final day in [1, 3, 8, 10, 15, 17, 22]) {
        await squat(DateTime(2026, 12, day, 18));
      }
      await lifted(DateTime(2026, 12, 23, 18));
    });
    await tester.show(part(BodyPartsPart(now: clock)));
    expect(find.text('Nothing for back, shoulders, arms or belly in the last 4 weeks.'), findsOneWidget);
    expect(find.textContaining('least for'), findsNothing);
  });

  test('the most and the least are named only when each is alone', () {
    String? say(List<int> sets) =>
        fourWeeksSays(Map.fromIterables(['Chest', 'Back', 'Legs', 'Shoulders', 'Arms', 'Core'], sets));
    expect(say([9, 5, 5, 5, 5, 2]), 'Most for chest, least for belly, in the last 4 weeks.');
    expect(say([9, 9, 5, 5, 5, 2]), 'Least for belly in the last 4 weeks.');
    expect(say([9, 5, 5, 5, 2, 2]), 'Most for chest in the last 4 weeks.');
    expect(say([9, 9, 5, 5, 2, 2]), isNull);
    expect(say([4, 4, 4, 4, 4, 4]), isNull);
    expect(say([4, 4, 4, 4, 4, 0]), 'Nothing for belly in the last 4 weeks.');
    expect(say([4, 4, 4, 4, 0, 0]), 'Nothing for arms or belly in the last 4 weeks.');
    // No strength work at all says nothing, not six parts.
    expect(say([0, 0, 0, 0, 0, 0]), isNull);
  });

  testWidgets('one set in four weeks is not an average of none', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.core(() => lifted(DateTime(2026, 12, 8), exercise: 'lat-pulldown'));
    await tester.show(MusclesPage(now: clock));
    await tester.tapAndAnswer(find.text('4 weeks'));
    expect(find.bySemanticsLabel('Back: 1 set.'), findsOneWidget);
    expect(find.text('An average week.'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('a usual week needs three weeks of training behind it', (tester) async {
    await tester.core(() async {
      for (final day in [16, 18, 20, 22, 24, 26]) {
        await squat(DateTime(2026, 12, day, 18));
      }
    });
    await tester.show(part(BodyPartsPart(now: clock)));
    expect(find.textContaining('usual week'), findsNothing);
    await tester.core(() => squat(DateTime(2026, 12, 5, 18)));
    dataChanged.value++;
    await tester.show(const SizedBox());
    await tester.show(part(BodyPartsPart(now: clock)));
    expect(find.textContaining('usual week'), findsOneWidget);
  });

  testWidgets('a month of 31 days is divided into 31 days of weeks, not five weeks', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.core(() async {
      for (var day = 1; day <= 22; day++) {
        await squat(DateTime(2026, 12, day, 18));
      }
    });
    await tester.show(LookBackPage.month(DateTime(2026, 12), now: () => DateTime(2027, 1, 5)));
    // 22 sets in 31 days are 4.97 a week.
    await tester.scrollUntilVisible(
      find.bySemanticsLabel('Legs: 5 sets.'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    handle.dispose();
  });

  testWidgets('a month calls stronger only what was done in it', (tester) async {
    await tester.core(() async {
      await lifted(DateTime(2026, 9, 15), grams: 20000);
      await lifted(DateTime(2026, 10, 1), grams: 22500);
      await lifted(DateTime(2026, 10, 20), grams: 25000);
      await squat(DateTime(2026, 11, 10));
      await lifted(DateTime(2026, 12, 10), grams: 25000);
    });
    await tester.show(LookBackPage.month(DateTime(2026, 11), now: clock));
    await find_(tester, 'What you trained');
    expect(find.text('Stronger'), findsNothing);
  });

  testWidgets('a month that is over does not say now', (tester) async {
    await tester.core(() async {
      await squat(DateTime(2026, 10, 6));
      await squat(DateTime(2026, 11, 3), 45000);
      await squat(DateTime(2026, 11, 24), 50000);
    });
    await tester.show(LookBackPage.month(DateTime(2026, 11), now: () => DateTime(2026, 12, 1)));
    await find_(tester, '40 kg in October, 50 kg in November.');
  });

  testWidgets('a lift done once is said by its working set, not its warm-up', (tester) async {
    await tester.core(() async {
      core.PlannedSet of(core.SetType type, int reps) => core.PlannedSet(
        setType: type,
        target: core.Values(weightGrams: 40000, reps: reps),
        restS: 90,
      );
      final routine = await store.saveRoutine(
        routine: core.Routine(
          id: 0,
          name: 'Legs',
          exercises: [
            core.RoutineExercise(
              section: core.Section.workout,
              exerciseId: 'barbell-squat',
              notes: '',
              sets: [of(core.SetType.warmUp, 15), of(core.SetType.normal, 8)],
              alternatives: const [],
            ),
          ],
        ),
      );
      final at = DateTime(2026, 12, 28, 18).millisecondsSinceEpoch;
      final workout = await store.startWorkout(routineId: routine, nowMs: at);
      for (final set in workout.exercises.single.sets) {
        await store.completeSet(setId: set.id, nowMs: at);
      }
      await store.finishWorkout(name: 'Legs', notes: '', endedMs: at + 60000, updateRoutine: false);
    });
    final data = await tester.core(() => loadLifts(now));
    expect(data.lifts.single.once!.reps, 8);
  });

  testWidgets('the best is on the day it was done the most times', (tester) async {
    await tester.core(() async {
      await lifted(DateTime(2026, 11, 3), exercise: 'barbell-squat', grams: 50000, reps: 5);
      await lifted(DateTime(2026, 11, 10), exercise: 'barbell-squat', grams: 50000, reps: 8);
      await squat(DateTime(2026, 12, 28), 45000);
    });
    await tester.show(ExerciseHistoryPage('barbell-squat', now: clock));
    expect(find.text(bound('Your best was 50 kg, on 10 November.')), findsOneWidget);
    // The row under it says the same day and the same times.
    await find_(tester, bound('50 kg, 8 times'));
  });

  testWidgets('pounds: the lifts, the bests and the smaller step are all in pounds', (tester) async {
    await tester.core(() async {
      // 90, 95 and 100 lb, then 100 lb until it stands still: 41 days from 17 November, 5 whole weeks.
      for (final (day, grams) in [(3, 40823), (10, 43091), (17, 45359), (24, 45359)]) {
        await squat(DateTime(2026, 11, day, 18), grams);
      }
      for (final day in [1, 8, 15, 22, 28]) {
        await squat(DateTime(2026, 12, day, 18), 45359);
      }
      await changeSettings(settings.value.change(pounds: true));
    });
    final squatting = await tester.core(() => store.exercise(id: 'barbell-squat'));
    final lifts = await tester.core(() => loadLifts(now));
    expect(lifts.lifts.single.said, '95 lb in November, 100 lb now.');
    await tester.show(part(StuckNote(squatting, now: clock)));
    expect(find.text('The same for 5 weeks.'), findsOneWidget);
    expect(find.text('100 lb, 8 times, since 17 November. Three things people try:'), findsOneWidget);
    // 100 lb and 2.5.
    expect(find.text('A smaller step: 102.5 lb.'), findsOneWidget);
    await tester.show(BestsPage(now: clock));
    expect(find.text(bound('100 lb, your heaviest')), findsOneWidget);
  });

  testWidgets('a hold is said in time, and longer is its best', (tester) async {
    await tester.core(() async {
      await lifted(DateTime(2026, 12, 1), exercise: 'front-plank-on-elbows', grams: null, reps: null, seconds: 60);
      await lifted(DateTime(2026, 12, 28), exercise: 'front-plank-on-elbows', grams: null, reps: null, seconds: 75);
    });
    await tester.show(BestsPage(now: clock));
    expect(find.textContaining('1:15, your longest'), findsOneWidget);
  });

  testWidgets('the week from 28 December to 3 January is one week, said on the 4th', (tester) async {
    await tester.core(() async {
      await squat(DateTime(2026, 12, 14));
      await squat(DateTime(2026, 12, 21));
      await squat(DateTime(2026, 12, 29));
      await squat(DateTime(2027, 1, 3, 23));
    });
    final monday = DateTime(2027, 1, 4, 8);
    final last = await tester.core(() => lastPeriod(monday));
    expect(last!.said, 'Last week: 2 workouts.');
    await tester.show(part(GoingPart(now: () => monday)));
    // 14, 21, 28 December and 4 January: three of the four.
    expect(find.text(bound('You trained in 3 of the last 4 weeks.')), findsOneWidget);
    expect(find.text('3 weeks in a row.'), findsOneWidget);
    await tester.show(LookBackPage.week(DateTime(2026, 12, 28), now: () => monday));
    expect(find.text('28 December 2026 to 3 January'), findsOneWidget);
    await find_(tester, '1 more than the week before.');
  });

  testWidgets('a week with fewer than the one before compares nothing', (tester) async {
    await tester.core(() async {
      await squat(DateTime(2026, 12, 14));
      await squat(DateTime(2026, 12, 16));
      await squat(DateTime(2026, 12, 21));
    });
    await tester.show(LookBackPage.week(DateTime(2026, 12, 21), now: clock));
    // Down to the end, where the line would be.
    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await tester.answer();
    expect(find.textContaining('week before'), findsNothing);
    expect(find.textContaining('than the week'), findsNothing);
  });

  testWidgets('on the 1st the month before is said, and after a long break nothing', (tester) async {
    await tester.core(() => squat(DateTime(2026, 12, 31, 18)));
    final first = await tester.core(() => lastPeriod(DateTime(2027, 1, 1, 8)));
    expect(first!.said, 'Last month: 1 workout.');
    expect(await tester.core(() => lastPeriod(DateTime(2027, 3, 1))), isNull);
  });

  test('a week away is compared across the new year by its days', () {
    final then = DateTime(2026, 12, 29, 23).millisecondsSinceEpoch;
    final at = DateTime(2027, 1, 5, 1).millisecondsSinceEpoch;
    expect(sinceLast(core.LastSame(startedMs: then, sets: 5, setsNow: 6), at), '1 more set than last Tuesday.');
  });

  testWidgets('the Done page says the weeks from the fourth on, on the first workout of one', (tester) async {
    // Shown as each is saved: the third week, the fourth, then a second workout of the fourth.
    for (final (at, said) in [
      (DateTime(2026, 12, 7, 18), 0),
      (DateTime(2026, 12, 14, 18), 0),
      (DateTime(2026, 12, 21, 18), 0),
      (DateTime(2026, 12, 28, 18), 1),
      (DateTime(2026, 12, 29, 7), 0),
    ]) {
      final id = await tester.core(() => squat(at));
      await tester.show(DonePage(id, before: const {}));
      expect(find.textContaining('You trained in'), findsNWidgets(said), reason: '$at');
      await tester.show(const SizedBox());
    }
  });

  testWidgets('when one usually goes is said from the eighth workout', (tester) async {
    await tester.core(() async {
      for (var day = 1; day <= 7; day++) {
        await squat(DateTime(2026, 12, day, 18));
      }
    });
    Future<String?> usual() =>
        tester.core(() async => usualText(await store.workoutsBetween(fromMs: 0, toMs: now.millisecondsSinceEpoch)));
    expect(await usual(), isNull);
    await tester.core(() => squat(DateTime(2026, 12, 8, 18)));
    expect(await usual(), isNotNull);
  });
}
