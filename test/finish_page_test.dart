import 'dart:async';

import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/week/week_strip.dart';
import 'package:fit_app/workout/done_page.dart';
import 'package:fit_app/workout/finish_page.dart';
import 'package:fit_app/workout/open_workout.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/live_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'live_support.dart';
import 'live_ui.dart';
import 'support.dart';
import 'week_support.dart' show WeekTester, on;

extension on WidgetTester {
  /// Starts from a routine, does [done] bench sets and opens the finish page.
  Future<void> finishAfter(int done, {double textScale = 1, Future<void> Function()? change}) async {
    await runAsync(() async {
      await live.start(await upper());
      for (var i = 0; i < done; i++) {
        await live.complete(live.benchSets[i].id);
      }
      await live.skipRest();
      await change?.call();
    });
    clock += 52 * 60000;
    await show(const LivePage(), textScale: textScale);
    await pump(Settle.time);
    await finishNow();
  }
}

void main() {
  useLiveModel();

  testWidgets('says what was done and what was not, and saves', (tester) async {
    await tester.finishAfter(2);
    // A giant number with its words beside it, read out as one sentence.
    expect(find.bySemanticsLabel('2 sets in 52 min.'), findsOneWidget);
    expect(find.text('2 sets are not done'), findsOneWidget);
    expect(find.text('2 × 22.5 kg'), findsOneWidget);
    expect(find.text('Not done'), findsOneWidget);
    expect(find.text('Update the routine?'), findsNothing);

    await tester.hit(find.text('Go back'));
    expect(find.text('Set 3 of 3'), findsOneWidget);
    await tester.finishNow();
    await tester.enterText(
      find.descendant(of: find.widgetWithText(Labelled, 'Name'), matching: find.byType(TextField)),
      'Chest day',
    );
    await tester.hit(find.text('Add a note'));
    await tester.enterText(
      find.descendant(of: find.widgetWithText(Labelled, 'Note'), matching: find.byType(TextField)),
      'Felt good',
    );
    // The cursor handle of the note hangs over the button until the keyboard is closed.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(seconds: 1));
    await tester.hit(find.text('Save workout'));

    expect(live.workout, null);
    await tester.runAsync(() async {
      final saved = (await store.workouts(limit: 10)).single;
      expect(saved.name, 'Chest day');
      expect(saved.sets, 2);
      expect(saved.endedMs, clock);
      expect((await store.workout(id: saved.id)).notes, 'Felt good');
    });
  });

  testWidgets('asks about the routine only when it changed, and updates it when told to', (tester) async {
    await tester.finishAfter(1, change: () => live.addExercises(['dumbbell-curl']));
    expect(find.text('Update the routine?'), findsOneWidget);
    await tester.hit(find.byType(SlantSwitch));
    await tester.hit(find.text('Save workout'));
    await tester.runAsync(() async => expect((await store.routines()).single.exercises, hasLength(3)));
  });

  testWidgets('leaves the routine alone unless told', (tester) async {
    await tester.finishAfter(1, change: () => live.addExercises(['dumbbell-curl']));
    await tester.hit(find.text('Save workout'));
    await tester.runAsync(() async => expect((await store.routines()).single.exercises, hasLength(2)));
  });

  testWidgets('Discard asks first', (tester) async {
    await tester.finishAfter(1);
    await tester.hit(find.text('Discard'));
    expect(find.text('Discard this workout?'), findsOneWidget);
    await tester.hit(find.text('Keep it'));
    expect(live.workout, isNotNull);
    await tester.hit(find.text('Discard'));
    await tester.hit(find.widgetWithText(TextButton, 'Discard').last);
    expect(live.workout, null);
    await tester.runAsync(() async => expect(await store.workouts(limit: 10), isEmpty));
  });

  testWidgets('with no sets done there is only Discard and Go back', (tester) async {
    await tester.finishAfter(0);
    expect(find.text('No sets are done yet.'), findsOneWidget);
    expect(find.text('Save workout'), findsNothing);
    expect(find.text('Discard'), findsOneWidget);
    await tester.hit(find.text('Go back'));
    expect(find.text('Set 1 of 3'), findsOneWidget);
  });

  testWidgets('finished the next morning, it ends where the last set was done', (tester) async {
    await tester.runAsync(() async {
      await live.start(await upper());
      clock += 40 * 60000;
      await live.complete(live.benchSets.first.id);
    });
    final last = clock;
    clock += 840 * 60000;
    await tester.show(const Scaffold());
    unawaited(finishWorkout(tester.element(find.byType(Scaffold))));
    await tester.answer();
    await tester.pump(Settle.time);
    expect(tester.widget<FinishPage>(find.byType(FinishPage)).endedMs, last);
    expect(find.bySemanticsLabel('1 set in 40 min.'), findsOneWidget);
  });

  testWidgets('asked for twice at once, one page opens to finish on', (tester) async {
    await tester.runAsync(() async => live.start(await upper()));
    await tester.show(const Scaffold());
    final context = tester.element(find.byType(Scaffold));
    unawaited(finishWorkout(context));
    unawaited(finishWorkout(context));
    await tester.answer();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(FinishPage, skipOffstage: false), findsOneWidget);
  });

  testWidgets('nothing overflows at 200% text, with the routine question', (tester) async {
    await tester.finishAfter(1, textScale: 2, change: () => live.addExercises(['dumbbell-curl']));
    final e = tester.takeException();
    if (e is FlutterError) debugPrint(e.toStringDeep());
    expect(e, isNull);
    expect(tester.getRect(find.text('Save workout')).bottom, lessThanOrEqualTo(780));
    await tester.drag(find.byType(SingleChildScrollView).last, const Offset(0, -800));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });

  /// Saves from the finish page that is open.
  Future<void> save(WidgetTester tester) => tester.hit(find.text('Save workout'));

  testWidgets('after saving: what was done, today ticked, and what comes next', (tester) async {
    on(3);
    await tester.usualWeek();
    await tester.finishAfter(2);
    final handle = tester.ensureSemantics();
    await save(tester);

    expect(find.text('Upper done'), findsOneWidget);
    expect(find.text('1 left this week'), findsOneWidget);
    expect(find.bySemanticsLabel('Thursday, Legs, done'), findsOneWidget);
    expect(find.bySemanticsLabel('52 min, Time'), findsOneWidget);
    expect(find.bySemanticsLabel('2, Sets'), findsOneWidget);
    expect(find.text('Trained: chest.'), findsOneWidget);
    expect(find.text('Next, Friday'), findsOneWidget);
    expect(find.text('Push'), findsOneWidget);

    await tester.hit(find.text('Done'));
    expect(find.text('Upper done'), findsNothing);
    expect(find.text('Save workout'), findsNothing);
    handle.dispose();
  });

  testWidgets('the last planned day done: the whole week, and next week comes next', (tester) async {
    on(4);
    final week = await tester.usualWeek();
    for (final (routine, day) in [(week.push, 0), (week.pull, 1), (week.legs, 3)]) {
      await tester.done(routine, day);
    }
    await tester.finishAfter(1);
    await save(tester);
    expect(find.text('That is your whole week'), findsOneWidget);
    expect(find.text('Next, Monday'), findsOneWidget);
  });

  testWidgets('a missed day is not nagged about after saving', (tester) async {
    on(4);
    await tester.usualWeek();
    await tester.finishAfter(1);
    await save(tester);
    expect(find.textContaining('whole week'), findsNothing);
    expect(find.textContaining('missed'), findsNothing);
    expect(find.textContaining('left this week'), findsNothing);
  });

  testWidgets('without a week there is the tick but nothing next', (tester) async {
    on(3);
    await tester.finishAfter(1);
    await save(tester);
    expect(find.byType(WeekStrip), findsOneWidget);
    expect(find.textContaining('left this week'), findsNothing);
    expect(find.textContaining('Next,'), findsNothing);
    expect(find.text('Done'), findsOneWidget);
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
    await save(tester);
    expect(find.text('New best'), findsOneWidget);
    expect(find.text('Heaviest yet, 25 kg, was 22.5 kg'), findsOneWidget);
  });

  testWidgets('the saved page fits 320 px at 200% in both themes, with 48 px targets', (tester) async {
    on(3);
    await tester.usualWeek();
    await tester.finishAfter(2);
    await save(tester);
    final handle = tester.ensureSemantics();
    final saved = tester.widget(find.byType(DonePage));
    for (final dark in [true, false]) {
      await tester.show(const SizedBox());
      await tester.show(saved, textScale: 2, dark: dark);
      tester.view.physicalSize = const Size(320, 640);
      await tester.answer();
      expect(tester.takeException(), isNull);
      expect(tester.getRect(find.text('Done')).bottom, lessThanOrEqualTo(640));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -900));
      await tester.pump();
      expect(tester.takeException(), isNull);
    }
    handle.dispose();
  });

  testWidgets('a part of a minute is counted the same way before and after saving', (tester) async {
    await tester.runAsync(() async {
      await live.start(await upper());
      await live.complete(live.benchSets.first.id);
      await live.skipRest();
    });
    clock += 90000;
    await tester.show(const LivePage());
    await tester.pump(Settle.time);
    await tester.finishNow();
    expect(find.bySemanticsLabel('1 set in 1 min.'), findsOneWidget);
    await tester.hit(find.text('Save workout'));
    expect(find.text('1 min'), findsOneWidget);
  });
}
