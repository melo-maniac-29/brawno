// The parts of You and look back: what they say, from how much, and that they fit large words.
import 'package:fit_app/ui/parts.dart' show Figure;
import 'package:fit_app/app.dart';
import 'package:fit_app/progress/bests_page.dart';
import 'package:fit_app/progress/going.dart';
import 'package:fit_app/progress/look_back.dart';
import 'package:fit_app/progress/muscles_page.dart';
import 'package:fit_app/progress/stuck.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' as core;
import 'package:fit_app/workout/done_page.dart';
import 'package:fit_app/progress/series.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../progress_data.dart';
import '../support.dart';
import '../you_data.dart';

void main() {
  useRealStore();
  // A Tuesday.
  final now = DateTime(2026, 12, 29, 9);
  DateTime clock() => now;
  Widget part(Widget child) => Material(child: ListView(children: [child]));

  Future<void> squat(DateTime day) => lifted(day, exercise: 'barbell-squat', grams: 40000, reps: 8);

  test('the same workout last time is said only when it is as many sets or more', () {
    int at(int day) => DateTime(2026, 12, day, 18).millisecondsSinceEpoch;
    String? say(int then, int sets, int setsNow) =>
        sinceLast(core.LastSame(startedMs: at(then), sets: sets, setsNow: setsNow), at(29));
    expect(say(22, 15, 17), '2 more sets than last Tuesday.');
    expect(say(22, 16, 17), '1 more set than last Tuesday.');
    // The same as last time says nothing.
    expect(say(28, 17, 17), isNull);
    expect(say(1, 17, 17), isNull);
    expect(say(22, 18, 17), isNull);
    expect(say(22, 0, 17), isNull);
  });

  testWidgets('how often says the workouts, the weeks since the first and a run from three', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.show(part(GoingPart(now: clock)));
    expect(find.textContaining('workout'), findsNothing);

    await tester.core(() => squat(DateTime(2026, 12, 28, 18)));
    dataChanged.value++;
    await tester.show(part(GoingPart(now: clock)));
    expect(find.bySemanticsLabel(RegExp('^1 workout')), findsOneWidget);
    expect(find.text('This is your first week.'), findsNothing);
    expect(find.textContaining('Your first week:'), findsOneWidget);
    expect(find.textContaining('of the last'), findsNothing);

    await tester.core(() async {
      await squat(DateTime(2026, 12, 8, 18));
      await squat(DateTime(2026, 12, 15, 18));
    });
    dataChanged.value++;
    await tester.show(part(GoingPart(now: clock)));
    expect(find.bySemanticsLabel(RegExp('^3 workouts')), findsOneWidget);
    expect(find.text(bound('You trained in 3 of the last 4 weeks.')), findsOneWidget);
    // This week and last week and the one before it: Monday 21 had none.
    expect(find.textContaining('in a row'), findsNothing);
    // Four weeks, oldest first: the second bar is the week of 14 December.
    await tester.tapAt(tester.getTopLeft(find.bySemanticsLabel(RegExp('^Workouts by week'))) + const Offset(39, 40));
    await tester.answer();
    expect(find.text('14 to 20 December'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('what you train is a row for each part, with the plan as rings', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.core(() => squat(DateTime(2026, 12, 28, 18)));
    await tester.show(part(BodyPartsPart(now: clock)));
    expect(find.bySemanticsLabel('Legs: 1 set.'), findsOneWidget);
    expect(find.bySemanticsLabel('Belly: 0 sets.'), findsOneWidget);
    // One workout says no more than its rows.
    expect(find.textContaining('least for'), findsNothing);
    await tester.tapAndAnswer(find.bySemanticsLabel('Legs: 1 set.'));
    expect(find.textContaining('Barbell squat'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('a week says its workouts, its time and sets, and more only when it is more', (tester) async {
    await tester.core(() async {
      await squat(DateTime(2026, 12, 15, 18));
      await squat(DateTime(2026, 12, 21, 18));
      await lifted(DateTime(2026, 12, 23, 18), exercise: 'barbell-squat', grams: 45000, reps: 8);
    });
    await tester.show(LookBackPage.week(DateTime(2026, 12, 21), now: clock));
    for (final words in ['21 to 27 December', bound('1 h 20 min. 2 sets.'), '1 new best', 'What you trained']) {
      await tester.scrollUntilVisible(find.text(words), 100, scrollable: find.byType(Scrollable).first);
    }
    await tester.scrollUntilVisible(find.text('1 more than the week before.'), 100);
    // A week with fewer says its number and compares nothing; one with none has no count at all.
    await tester.show(LookBackPage.week(DateTime(2026, 12, 14), now: clock));
    expect(find.textContaining('than the week'), findsNothing);
    await tester.show(LookBackPage.week(DateTime(2026, 11, 2), now: clock));
    expect(find.textContaining('0 '), findsNothing);
  });

  testWidgets('a month says its days, when one usually goes, and the month before as it was', (tester) async {
    await tester.core(() async {
      for (final day in [2, 3, 9, 16]) {
        await squat(DateTime(2026, 11, day, 18));
      }
      for (final day in [1, 7, 8, 14, 15, 21, 22, 28]) {
        await squat(DateTime(2026, 12, day, 18));
      }
    });
    await tester.show(LookBackPage.month(DateTime(2026, 12), now: clock));
    expect(find.text('December'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is Figure && w.text == '8' && w.unit == 'workouts'), findsOneWidget);
    for (final words in ['You mostly go on Monday and Tuesday, in the evening.', 'November: 4 days.']) {
      await tester.scrollUntilVisible(find.text(words), 200, scrollable: find.byType(Scrollable).first);
    }
  });

  testWidgets('the doors offer the latest week and month with a workout', (tester) async {
    await tester.show(LookBackDoors(now: clock));
    expect(find.text('Your first week shows here after your first workout.'), findsOneWidget);
    await tester.core(() => squat(DateTime(2026, 12, 22, 18)));
    dataChanged.value++;
    await tester.show(LookBackDoors(now: clock));
    expect(find.text('Last week'), findsOneWidget);
    expect(find.text('December'), findsOneWidget);
  });

  testWidgets('Today\'s line is there on a Monday after a week with a workout', (tester) async {
    await tester.core(() => squat(DateTime(2026, 12, 22, 18)));
    final monday = await tester.core(() => lastPeriod(DateTime(2026, 12, 28, 8)));
    expect(monday!.said, 'Last week: 1 workout.');
    expect(await tester.core(() => lastPeriod(now)), isNull);
    expect(await tester.core(() => lastPeriod(DateTime(2027, 1, 4))), isNull);
  });

  testWidgets('bests are listed by month and narrowed by part', (tester) async {
    await tester.show(BestsPage(now: clock));
    expect(find.text('Your bests come from the second time you do an exercise.'), findsOneWidget);
    await tester.core(() async {
      await squat(DateTime(2026, 11, 10, 18));
      await lifted(DateTime(2026, 12, 12, 18), exercise: 'barbell-squat', grams: 47500, reps: 8);
    });
    dataChanged.value++;
    await tester.show(BestsPage(now: clock));
    expect(find.text('December'), findsOneWidget);
    expect(find.text('Barbell squat'), findsOneWidget);
    expect(find.text(bound('47.5 kg, your heaviest')), findsOneWidget);
    await tester.tapAndAnswer(find.text('Chest'));
    expect(find.text('No bests for chest yet.'), findsOneWidget);
  });

  testWidgets('a lift that stands still says so, with things to try', (tester) async {
    await tester.core(() async {
      for (var i = 0; i < 8; i++) {
        await squat(DateTime(2026, 11, 3 + 7 * i, 18));
      }
    });
    final squatting = await tester.core(() => store.exercise(id: 'barbell-squat'));
    await tester.show(part(StuckNote(squatting, now: clock)));
    expect(find.text('The same for 7 weeks.'), findsOneWidget);
    expect(find.text('40 kg, 8 times, since 3 November. Three things people try:'), findsOneWidget);
    expect(find.text('A smaller step: 41 kg.'), findsOneWidget);
    await tester.tapAndAnswer(find.text('Show me some'));
    expect(find.text('For the same muscles'), findsOneWidget);
  });

  testWidgets('every part fits 320 x 568 at 200%, light and dark, with targets to hit', (tester) async {
    await tester.core(() async {
      for (var i = 0; i < 10; i++) {
        await squat(DateTime(2026, 12, 28 - 2 * i, 18));
      }
      await lifted(DateTime(2026, 12, 28, 19), exercise: 'barbell-squat', grams: 60000, reps: 8);
    });
    final handle = tester.ensureSemantics();
    for (final dark in [true, false]) {
      for (final page in [
        part(GoingPart(now: clock)),
        part(BodyPartsPart(now: clock)),
        MusclesPage(now: clock, open: 'Legs'),
        LookBackPage.week(DateTime(2026, 12, 21), now: clock),
        LookBackPage.month(DateTime(2026, 12), now: clock),
        LookBackDoors(now: clock),
        BestsPage(now: clock),
      ]) {
        await tester.show(page, textScale: 2, dark: dark);
        tester.view.physicalSize = const Size(320, 568);
        await tester.answer();
        for (var i = 0; i < 5; i++) {
          expect(tester.takeException(), isNull);
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await tester.drag(find.byType(Scrollable).first, const Offset(0, -350), warnIfMissed: false);
          await tester.pumpAndSettle();
        }
      }
    }
    handle.dispose();
  });
}
