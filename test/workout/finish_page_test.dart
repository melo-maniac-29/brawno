import 'dart:async';
import 'dart:io';

import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' show DateChange, RoutineExercise, Section;
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/week/today_page.dart';
import 'package:fit_app/week/week.dart' show dateText;
import 'package:fit_app/workout/done_page.dart';
import 'package:fit_app/workout/finish_sheet.dart';
import 'package:fit_app/workout/open_workout.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/live_page.dart';
import 'package:fit_app/you/past_workout_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fonts.dart';
import '../live_support.dart';
import '../live_ui.dart';
import '../support.dart';
import '../week_support.dart' show WeekTester, date, on;

const _switch = 'Do it like this next time too';

Finder get _finish => find.widgetWithText(BigButton, 'Finish');

extension on WidgetTester {
  /// Starts from a routine, does [done] bench sets and opens the live page [later] milliseconds on.
  Future<void> workedOut(
    int done, {
    double textScale = 1,
    Future<void> Function()? change,
    int later = 52 * 60000,
  }) async {
    await runAsync(() async {
      await live.start(await upper());
      for (var i = 0; i < done; i++) {
        await live.complete(live.benchSets[i].id);
      }
      await live.skipRest();
      await change?.call();
    });
    clock += later;
    await show(const LivePage(), textScale: textScale);
    await pump(Settle.time);
  }

  /// The same, then "Finish now" from the whole workout.
  Future<void> finishAfter(int done, {double textScale = 1, Future<void> Function()? change, int? later}) async {
    await workedOut(done, textScale: textScale, change: change, later: later ?? 52 * 60000);
    await finishNow();
  }

  /// Saves from the sheet that is open.
  Future<void> save() => hit(_finish.last);

  /// Does every set, so that "All done" is there.
  Future<void> allDone({int later = 52 * 60000, Future<void> Function()? change}) async {
    await runAsync(() async {
      await live.start(await upper());
      await change?.call();
      for (final row in live.workout!.exercises) {
        for (final set in row.sets) {
          await live.complete(set.id);
        }
      }
      await live.skipRest();
    });
    clock += later;
    await show(const LivePage());
    await pump(Settle.time);
    expect(find.text('All done'), findsOneWidget);
  }

  Future<int> savedWorkouts() async => (await runAsync(() => store.workouts(limit: 10)))!.length;
}

void main() {
  useAppFonts();
  useLiveModel();

  testWidgets('finishing with sets left says how many are done, and saves', (tester) async {
    await tester.finishAfter(2);
    expect(find.text('Finish now?'), findsOneWidget);
    final sets = (await tester.runAsync(live.finishCheck))!;
    expect(find.text('2 of ${2 + sets.undone} sets are done. They are saved.'), findsOneWidget);
    expect(find.text(_switch), findsNothing);

    await tester.hit(find.text('Go on'));
    expect(find.text('Finish now?'), findsNothing);
    expect(live.workout, isNotNull);
    await tester.finishNow();
    await tester.save();

    expect(live.workout, null);
    expect(find.byType(DonePage), findsOneWidget);
    await tester.runAsync(() async {
      final saved = (await store.workouts(limit: 10)).single;
      expect((saved.name, saved.sets, saved.endedMs), ('Upper', 2, clock));
    });
  });

  testWidgets('with everything done, Finish saves at once', (tester) async {
    await tester.allDone();
    await tester.hit(_finish);
    expect(find.text('Finish now?'), findsNothing);
    expect(find.byType(DonePage), findsOneWidget);
    expect(await tester.savedWorkouts(), 1);
  });

  testWidgets('a double tap on Finish saves once', (tester) async {
    await tester.allDone();
    await tester.tap(_finish);
    await tester.tap(_finish, warnIfMissed: false);
    await tester.answer();
    await tester.pump(const Duration(seconds: 1));
    expect(await tester.savedWorkouts(), 1);
    expect(find.byType(DonePage), findsOneWidget);
  });

  testWidgets('asks about the plan only when the workout changed, and changes it when told to', (tester) async {
    await tester.finishAfter(1, change: () => live.addExercises(['dumbbell-curl']));
    expect(find.text(_switch), findsOneWidget);
    expect(find.text('You changed exercises or sets today.'), findsOneWidget);
    expect(tester.getSize(find.byType(SwitchRow)).height, greaterThanOrEqualTo(64));
    await tester.hit(find.text(_switch));
    await tester.save();
    await tester.runAsync(() async => expect((await store.routines()).single.exercises, hasLength(3)));
  });

  testWidgets('leaves the plan alone unless told', (tester) async {
    await tester.finishAfter(1, change: () => live.addExercises(['dumbbell-curl']));
    await tester.save();
    await tester.runAsync(() async => expect((await store.routines()).single.exercises, hasLength(2)));
  });

  testWidgets('a changed workout with everything done is asked about on All done, off', (tester) async {
    await tester.allDone(change: () => live.addSet(live.workout!.exercises.first.id));
    expect(find.text(_switch), findsOneWidget);
    expect(find.text('You changed exercises or sets today.'), findsOneWidget);
    expect(tester.getBottomLeft(find.byType(SwitchRow)).dy, lessThanOrEqualTo(tester.getTopLeft(_finish).dy));
    await tester.hit(_finish);
    expect(find.text('Finish now?'), findsNothing);
    expect(find.byType(DonePage), findsOneWidget);
    await tester.runAsync(() async => expect((await store.routines()).single.exercises.first.sets, hasLength(3)));
  });

  testWidgets('turned on there, the plan is as today was', (tester) async {
    await tester.allDone(change: () => live.addSet(live.workout!.exercises.first.id));
    await tester.hit(find.text(_switch));
    await tester.hit(_finish);
    await tester.runAsync(() async => expect((await store.routines()).single.exercises.first.sets, hasLength(4)));
  });

  testWidgets('All done with nothing changed has no switch', (tester) async {
    await tester.allDone();
    expect(find.text(_switch), findsNothing);
    expect(find.textContaining('Your last set was'), findsNothing);
  });

  testWidgets('Delete it asks first', (tester) async {
    await tester.finishAfter(1);
    await tester.hit(find.text('Delete it'));
    expect(find.text('Delete this workout?'), findsOneWidget);
    await tester.hit(find.text('Keep it'));
    expect(live.workout, isNotNull);
    await tester.finishNow();
    await tester.hit(find.text('Delete it'));
    await tester.hit(find.widgetWithText(BigButton, 'Delete'));
    expect(live.workout, null);
    expect(await tester.savedWorkouts(), 0);
    expect(find.byType(DonePage), findsNothing);
  });

  testWidgets('with nothing done there is nothing to save', (tester) async {
    await tester.finishAfter(0);
    expect(find.text('Nothing done yet'), findsOneWidget);
    expect(find.text('There is nothing to save. End this workout?'), findsOneWidget);
    expect(_finish, findsNothing);
    await tester.hit(find.widgetWithText(BigButton, 'Go on'));
    expect(onSet('Set 1 of 3'), findsOneWidget);
    await tester.finishNow();
    await tester.hit(find.text('End it'));
    expect(live.workout, null);
    expect(await tester.savedWorkouts(), 0);
  });

  testWidgets('asked for twice at once, one page opens to finish on', (tester) async {
    await tester.runAsync(() async => live.start(await upper()));
    await tester.show(const Scaffold());
    final context = tester.element(find.byType(Scaffold));
    unawaited(finishWorkout(context));
    unawaited(finishWorkout(context));
    await tester.answer();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(FinishSheet, skipOffstage: false), findsOneWidget);
  });

  testWidgets('2:59 after the last set the workout ends now', (tester) async {
    await tester.finishAfter(1, later: 2 * 3600000 + 59 * 60000);
    expect(find.textContaining('Your last set was'), findsNothing);
    await tester.save();
    await tester.runAsync(() async => expect((await store.workouts(limit: 1)).single.endedMs, clock));
  });

  testWidgets('3:01 after the last set it ends at that set, and says so', (tester) async {
    // Yesterday evening.
    on(3, 18);
    await tester.finishAfter(1, later: 14 * 3600000);
    final last = clock - 14 * 3600000;
    expect(find.textContaining('Your last set was yesterday at 18:00, so the workout ends there.'), findsOneWidget);
    await tester.save();
    await tester.runAsync(() async => expect((await store.workouts(limit: 1)).single.endedMs, last));
  });

  testWidgets('All done long after says where the workout ends, and Finish saves it so', (tester) async {
    on(3, 18);
    await tester.allDone(later: 14 * 3600000);
    final last = clock - 14 * 3600000;
    expect(
      find.text('4 sets in 1 min. Your last set was yesterday at 18:00, so the workout ends there.'),
      findsOneWidget,
    );
    expect(await tester.savedWorkouts(), 0);
    await tester.hit(_finish);
    expect(find.text('Finish now?'), findsNothing);
    await tester.runAsync(() async => expect((await store.workouts(limit: 1)).single.endedMs, closeTo(last, 10)));
  });

  testWidgets('"Finish now" asks in its sheet, also when all is done', (tester) async {
    await tester.allDone();
    await tester.finishNow();
    expect(await tester.savedWorkouts(), 1, reason: 'nothing to say: it saves at once, as before');
  });

  testWidgets('the sheet fits 320 px at 200% text, with the question about the plan', (tester) async {
    await tester.finishAfter(1, textScale: 2, change: () => live.addExercises(['dumbbell-curl']));
    tester.view.physicalSize = const Size(320, 640);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(_finish);
    await tester.ensureVisible(find.text('Delete it'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('after saving: what was done, today ticked, and what comes next', (tester) async {
    on(3);
    await tester.usualWeek();
    await tester.finishAfter(2);
    final handle = tester.ensureSemantics();
    await tester.save();

    expect(find.bySemanticsLabel('Done, Upper'), findsOneWidget);
    expect(find.bySemanticsLabel('Thursday, 52 minutes'), findsOneWidget);
    expect(find.text('2 sets.'), findsOneWidget);
    expect(find.textContaining('new best'), findsNothing, reason: 'none is not said');
    // Without a new best, the exercise with the most work.
    expect(find.text('Dumbbell press'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^This week, .*Thursday done')), findsOneWidget);
    expect(find.text('Next: Push, on Friday.'), findsOneWidget);
    expect(find.textContaining('Trained'), findsNothing);
    expect(find.textContaining('Your best'), findsNothing);

    await tester.hit(find.widgetWithText(BigButton, 'Close'));
    expect(find.byType(DonePage), findsNothing);
    handle.dispose();
  });

  testWidgets('a screen reader hears the page from Done down to the week', (tester) async {
    on(3);
    await tester.usualWeek();
    await tester.finishAfter(2);
    final handle = tester.ensureSemantics();
    await tester.save();
    final heard = [
      for (final n in tester.semantics.simulatedAccessibilityTraversal())
        if (n.label != '') n.label.split('\n').first,
    ];
    expect(heard.sublist(0, 6), [
      'Share a picture',
      'Done, Upper',
      'Upper.',
      'Thursday, 52 minutes',
      'That was the first one.',
      '2 sets.',
    ]);
    expect(heard[6], startsWith('Dumbbell press'));
    expect(heard[7], 'This week');
    // Under the result one quiet word, not a list of things to do.
    expect(heard, containsAllInOrder(['Next: Push, on Friday.', 'More', 'Close']));
    expect(heard, isNot(contains('Add a note')));
    await tester.hit(find.text('More'));
    expect(find.text('Add a note'), findsOneWidget);
    expect(find.text('Fix a mistake'), findsOneWidget);
    expect(find.text('Share your week'), findsNothing, reason: 'the week is not whole yet');
    handle.dispose();
  });

  testWidgets('the last planned day done: the whole week, and next week comes next', (tester) async {
    on(4);
    final week = await tester.usualWeek();
    for (final (routine, day) in [(week.push, 0), (week.pull, 1), (week.legs, 3)]) {
      await tester.done(routine, day);
    }
    await tester.finishAfter(1);
    await tester.save();
    expect(find.text('That is your whole week.'), findsOneWidget);
    await tester.hit(find.text('More'));
    expect(find.text('Share your week'), findsOneWidget);
    expect(find.text('Next: Push, on Monday.'), findsOneWidget);
  });

  testWidgets('a week with nothing planned is not said to be whole', (tester) async {
    on(4);
    await tester.usualWeek();
    await tester.runAsync(
      () => store.setDates(changes: [for (var i = 0; i < 7; i++) DateChange(date: dateText(date(i)))]),
    );
    await tester.finishAfter(1);
    await tester.save();
    expect(find.textContaining('whole week'), findsNothing);
  });

  testWidgets('without a week in use, a changed date done is not a whole week', (tester) async {
    on(4);
    final push = await tester.workoutOf('Push', bench);
    await tester.runAsync(() => store.setDate(date: dateText(date(4)), routineId: push));
    await tester.done(push, 4);
    await tester.finishAfter(1);
    await tester.save();
    expect(find.textContaining('whole week'), findsNothing);
  });

  testWidgets('after only a warm-up, what comes next is today’s workout', (tester) async {
    on(4);
    await tester.usualWeek();
    await tester.runAsync(() async {
      final set = List.filled(1, planned(grams: 10000, reps: 10));
      final id = await saveRoutine([
        RoutineExercise(section: Section.warmUp, exerciseId: pulldown, notes: '', sets: set, alternatives: const []),
        item(bench, set),
      ], name: 'Today');
      await store.setDate(date: dateText(date(4)), routineId: id);
      await live.start(id);
      await live.complete(live.workout!.exercises.first.sets.first.id);
      await live.skipRest();
    });
    await tester.show(const LivePage());
    await tester.pump(Settle.time);
    await tester.finishNow();
    await tester.save();
    expect(find.text('Still to do today: Today.'), findsOneWidget);
    // The warm-up alone is not a workout: You has no star for it either.
    expect(find.text('That was the first one.'), findsNothing);
    expect(find.text('Only the warm-up this time. It is saved.'), findsOneWidget);
  });

  for (final (grams, reps, said) in [
    (27500, 10, '27.5\u00a0kg, 10\u00a0times, your best yet'),
    (20000, 16, '20\u00a0kg, 16\u00a0times, your best yet'),
  ]) {
    testWidgets('a best that is not the heaviest says what is best: $said', (tester) async {
      await tester.runAsync(() async {
        await live.start(await upper());
        final first = live.benchSets[0];
        await live.setValues(first.id, (v) => v.change(grams: 30000, reps: 5));
        await live.complete(first.id);
        await live.finish(name: 'Before', notes: '', endedMs: clock + 1000, updateRoutine: false);
      });
      clock += 86400000;
      await tester.finishAfter(
        0,
        change: () async {
          final set = live.benchSets[0];
          await live.setValues(set.id, (v) => v.change(grams: grams, reps: reps));
          await live.complete(set.id);
          await live.skipRest();
        },
      );
      await tester.save();
      expect(find.text(said), findsOneWidget);
    });
  }

  testWidgets('a clock set back an hour never ends the workout before its last set', (tester) async {
    late int done;
    await tester.runAsync(() async {
      await live.start(await upper());
      clock += 20 * 60000;
      await live.complete(live.benchSets.first.id);
      done = clock;
      await live.skipRest();
    });
    clock -= 3600000;
    await tester.show(const LivePage());
    await tester.pump(Settle.time);
    await tester.finishNow();
    await tester.save();
    await tester.runAsync(() async => expect((await store.workouts(limit: 1)).single.endedMs, done));
  });

  testWidgets('Finish it says why when the workout cannot be checked', (tester) async {
    await tester.runAsync(() async {
      await live.start(await upper());
      await live.complete(live.benchSets.first.id);
      await live.skipRest();
    });
    // Long enough ago for Today to offer to finish it.
    clock += 5 * 3600000;
    await tester.show(const Scaffold(body: TodayPage()));
    await tester.pump(Settle.time);
    await tester.runAsync(store.discardWorkout);
    await tester.tap(find.text('Finish'));
    await tester.answer();
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('No workout is running'), findsOneWidget);
  });

  testWidgets('a second Finish while the first is asking does nothing', (tester) async {
    await tester.workedOut(1);
    final context = tester.element(find.byType(LivePage));
    unawaited(finishWorkout(context));
    unawaited(finishWorkout(context));
    await tester.answer();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Finish now?', skipOffstage: false), findsOneWidget);
  });

  testWidgets('a missed day is not mentioned after saving', (tester) async {
    on(4);
    await tester.usualWeek();
    await tester.finishAfter(1);
    await tester.save();
    expect(find.textContaining('whole week'), findsNothing);
    expect(find.textContaining('missed'), findsNothing);
  });

  testWidgets('without a plan there are no bars and nothing next', (tester) async {
    on(3);
    await tester.finishAfter(1);
    await tester.save();
    expect(find.byType(DayBars), findsNothing);
    expect(find.textContaining('Next'), findsNothing);
    expect(find.text('Done.'), findsOneWidget);
    expect(find.text('That was the first one.'), findsOneWidget);
    // One set is a page too: the time, the set and what was lifted.
    expect(find.text('1 set.'), findsOneWidget);
    expect(find.text('Dumbbell press'), findsOneWidget);
    expect(find.text('1 set, 22.5 kg'), findsOneWidget);
  });

  testWidgets('a new best says what it was before', (tester) async {
    await tester.runAsync(() async {
      await live.start(await upper());
      await live.complete(live.benchSets[0].id);
      await live.finish(name: 'Before', notes: '', endedMs: clock + 1000, updateRoutine: false);
    });
    clock += 86400000;
    await tester.finishAfter(
      1,
      change: () async {
        final set = live.benchSets[1];
        await live.setValues(set.id, (v) => v.change(grams: 25000));
        await live.complete(set.id);
      },
    );
    final handle = tester.ensureSemantics();
    await tester.save();
    expect(find.textContaining('the first one'), findsNothing);
    expect(find.text('New today'), findsOneWidget);
    expect(find.text('25 kg, your heaviest yet'), findsOneWidget);
    expect(find.bySemanticsLabel('Dumbbell press, 25 kilograms, your heaviest yet'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('a note is added after saving, shown, and can be changed', (tester) async {
    await tester.finishAfter(1);
    await tester.save();
    await tester.hit(find.text('More'));
    await tester.hit(find.text('Add a note'));
    await tester.enterText(find.byType(TextField), 'Left shoulder felt better.');
    await tester.hit(find.widgetWithText(BigButton, 'Save'));
    expect(find.text('“Left shoulder felt better.”'), findsOneWidget);
    await tester.hit(find.text('More'));
    expect(find.text('Add a note'), findsNothing);
    await tester.hit(find.text('Change the note'));
    expect(find.widgetWithText(TextField, 'Left shoulder felt better.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Better.');
    await tester.hit(find.widgetWithText(BigButton, 'Save'));
    await tester.runAsync(() async {
      final saved = (await store.workouts(limit: 1)).single;
      final workout = await store.workout(id: saved.id);
      expect((workout.notes, saved.sets, saved.endedMs), ('Better.', 1, clock));
    });
  });

  testWidgets('Correct it opens the workout, and deleting it there closes this page too', (tester) async {
    await tester.finishAfter(1);
    await tester.save();
    await tester.hit(find.text('More'));
    await tester.hit(find.text('Fix a mistake'));
    expect(find.byType(PastWorkoutPage), findsOneWidget);
    await tester.hit(find.text('Delete'));
    await tester.hit(find.widgetWithText(BigButton, 'Delete'));
    expect(find.byType(PastWorkoutPage), findsNothing);
    expect(find.byType(DonePage), findsNothing);
    expect(await tester.savedWorkouts(), 0);
  });

  testWidgets('a save that fails leaves the workout running, with the reason', (tester) async {
    await tester.allDone();
    await tester.runAsync(() async {
      final result = await Process.run('sqlite3', [
        storePath,
        "CREATE TRIGGER full BEFORE UPDATE ON workouts BEGIN SELECT RAISE(ABORT, 'No room left'); END",
      ]);
      expect(result.exitCode, 0, reason: '${result.stderr}');
    });
    await tester.hit(_finish);
    expect(find.textContaining('No room left'), findsOneWidget);
    expect(live.workout, isNotNull);
    expect(find.byType(DonePage), findsNothing);
  });

  testWidgets('one short vibration when the page comes, also with reduced motion', (tester) async {
    final felt = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') felt.add('${call.arguments}');
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    on(3);
    await tester.usualWeek();
    await tester.finishAfter(2);
    felt.clear();
    await tester.save();
    expect(felt, ['HapticFeedbackType.mediumImpact']);
    // Nothing moves: the bar is full as soon as it is there.
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('the saved page fits 320 px at 200% in both themes, with 48 px targets', (tester) async {
    on(3);
    await tester.usualWeek();
    await tester.finishAfter(2);
    await tester.save();
    final handle = tester.ensureSemantics();
    final saved = tester.widget(find.byType(DonePage));
    for (final dark in [true, false]) {
      await tester.show(const SizedBox());
      await tester.show(saved, textScale: 2, dark: dark);
      tester.view.physicalSize = const Size(320, 640);
      await tester.answer();
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      // Here the button scrolls with the page, and is at its end.
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getRect(find.widgetWithText(BigButton, 'Close')).bottom, lessThanOrEqualTo(640));
    }
    handle.dispose();
  });

  testWidgets('a part of a minute is counted the same way before and after saving', (tester) async {
    await tester.allDone(later: 90000);
    expect(find.textContaining(RegExp(r' in 1 min$')), findsOneWidget);
    await tester.hit(_finish);
    expect(find.bySemanticsLabel(RegExp(r', 1 minute$')), findsOneWidget);
  });
}
