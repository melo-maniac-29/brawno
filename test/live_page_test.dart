import 'dart:io';

import 'package:fit_app/workout/number_pad.dart';
import 'package:fit_app/workout/amount.dart';
import 'package:fit_app/workout/running_bar.dart';
import 'package:fit_app/workout/open_workout.dart';
import 'package:fit_app/app.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' as core;
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/shapes.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/workout/live_exercises.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/live_page.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'live_support.dart';
import 'support.dart';

Finder _bar() => find.byType(RunningBar);
Finder _tick([int number = 1]) => find.bySemanticsLabel(RegExp(', set $number not done\$')).first;

extension on WidgetTester {
  /// Starts from a routine and shows the live page.
  Future<void> open({Future<int> Function()? routine, double textScale = 1, bool dark = true}) async {
    await runAsync(() async => live.start(await (routine ?? upper)()));
    await show(const LivePage(), textScale: textScale, dark: dark);
    if (textScale == 2) {
      view.physicalSize = const Size(320, 780);
      await pump();
    }
    await ready();
  }

  /// Lets the core finish without letting the guard against double taps run out.
  Future<void> answerQuickly(int done) async {
    for (var turn = 0; live.done != done && turn < 100; turn++) {
      await runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await pump(const Duration(milliseconds: 1));
    }
    await pump(const Duration(milliseconds: 50));
    expect(live.done, done);
  }

  /// Waits out the moment in which a new dock ignores taps.
  Future<void> ready() => pump(Settle.time);

  Future<void> hit(Finder finder) async {
    await tap(finder);
    await answer();
    await ready();
  }

  Future<void> step(String field, String direction) async {
    await hit(find.bySemanticsLabel(RegExp(', set 1, .* $field, type a number')).first);
    await hit(find.bySemanticsLabel('$direction $field'));
    await hit(find.text('OK'));
  }
}

void main() {
  useLiveModel();

  testWidgets('edit second exercise in place', (tester) async {
    await tester.open();
    expect(find.text('Last time'), findsNWidgets(2));
    final first = live.benchSets.first.id;
    final second = live.workout!.exercises.last.sets.single.id;
    await tester.hit(find.text('45'));
    await tester.hit(find.bySemanticsLabel('More kg'));
    await tester.hit(find.text('Next'));
    await tester.hit(find.bySemanticsLabel('Less reps'));
    await tester.hit(find.text('OK'));
    await tester.runAsync(live.load);
    expect(live.setById(first)!.values, const core.Values(weightGrams: 22500, reps: 10));
    expect(live.setById(second)!.values, const core.Values(weightGrams: 47500, reps: 11));
    expect(live.workout!.currentSet, first);
  });

  testWidgets('a saved late set is brought into view without building the entire workout', (tester) async {
    await tester.runAsync(() async {
      await live.start(
        await saveRoutine([
          for (var i = 0; i < 12; i++) item(bench, [planned(grams: 22500, reps: 10)]),
          item(pulldown, [planned(grams: 45000, reps: 12)]),
        ]),
      );
      await live.select(live.workout!.exercises.last.sets.single.id);
      live = newModel();
      await live.load();
    });
    await tester.show(const LivePage());
    await tester.pumpAndSettle();
    expect(find.text('45').hitTestable(), findsOneWidget);
    expect(find.text('Last time').evaluate().length, lessThan(13));
  });

  testWidgets('resume shows the whole current exercise, and ticking inside it does not move the page', (tester) async {
    await tester.runAsync(() async {
      await live.start(
        await saveRoutine([
          item(bench, List.filled(5, planned(grams: 22500, reps: 10))),
          item(pulldown, List.filled(5, planned(grams: 45000, reps: 12))),
        ]),
      );
      await live.select(live.workout!.exercises.last.sets.first.id);
      live = newModel();
      await live.load();
    });
    await tester.show(const LivePage());
    await tester.pumpAndSettle();
    final list = tester.getRect(find.byType(ListView));
    final exercise = tester.getRect(find.byType(LiveExercise).last);
    expect(exercise.height, lessThanOrEqualTo(list.height));
    expect(exercise.top, greaterThanOrEqualTo(list.top));
    expect(exercise.bottom, lessThanOrEqualTo(list.bottom));

    final position = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    final before = position.pixels;
    await tester.ready();
    await tester.hit(find.byWidgetPredicate((w) => w is SetTick && w.current));
    expect(live.done, 1);
    expect(position.pixels, before);
  });

  testWidgets('editing a completed set leaves the next set and rest running', (tester) async {
    await tester.open();
    await tester.hit(_tick());
    final next = live.benchSets[1].id;
    final ends = live.workout!.rest!.endsAtMs;
    await tester.step('reps', 'Less');
    expect(live.benchSets.first.values.reps, 9);
    expect(live.benchSets.first.doneAtMs, isNotNull);
    expect(live.workout!.currentSet, next);
    expect(live.workout!.rest!.endsAtMs, ends);
    expect(alert.at, ends);
  });

  testWidgets('one tap on Done completes the prefilled set and starts the rest', (tester) async {
    await tester.open();
    expect(find.text('Set 1 of 3'), findsOneWidget);
    await tester.hit(_tick());
    expect(live.done, 1);
    expect(find.text('1:30'), findsOneWidget);
    expect(find.text('Set 2 of 3'), findsOneWidget);
    expect(find.bySemanticsLabel('Dumbbell bench press, set 2, 22.5 kg, type a number'), findsOneWidget);
    expect(find.bySemanticsLabel('Dumbbell bench press, set 2, 10 reps, type a number'), findsOneWidget);
  });

  testWidgets('fetches the 3D of the current exercise ahead, and a failure is not a worry', (tester) async {
    await tester.open();
    fakeClips.download.completeError(Exception('offline'));
    await tester.answer();
    expect(fakeClips.asked, ['dumbbell-bench-press male']);
    expect(tester.takeException(), isNull);
    expect(live.error, isNull);
  });

  testWidgets('logging after opening an empty exercise follows the next set and demo', (tester) async {
    await tester.open();
    await tester.runAsync(() => live.removeSet(live.workout!.exercises.last.sets.single.id));
    await tester.pump();
    await tester.hit(find.text('Lat pulldown'));
    await tester.hit(_tick());
    await tester.hit(find.text('Skip'));
    expect(tester.widget<ExerciseImage>(find.byKey(const ValueKey(bench))).moving, isTrue);
    expect(_tick(2).hitTestable(), findsOneWidget);
  });

  testWidgets('repeat after rebuild cannot undo, another tick and later undo still work', (tester) async {
    await tester.open();
    await tester.tap(_tick());
    for (var i = 0; i < 30 && live.done == 0; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 10));
    }
    final undo = find.bySemanticsLabel('Dumbbell bench press, set 1 done, tap to undo');
    expect(undo, findsOneWidget);
    await tester.tap(undo);
    await tester.pump(const Duration(milliseconds: 10));
    await tester.tap(_tick(2));
    await tester.answer();
    await tester.ready();
    expect(live.benchSets.first.doneAtMs, isNotNull);
    expect(live.benchSets[1].doneAtMs, isNotNull);
    expect(live.done, 2);
    await tester.hit(undo);
    expect(live.done, 1);
    expect(live.benchSets.first.doneAtMs, isNull);
  });

  testWidgets('two fast taps on Done complete one set and keep the rest', (tester) async {
    await tester.open();
    await tester.tap(_tick());
    await tester.tap(_tick());
    await tester.answer();
    expect(live.done, 1);
    expect(find.text('1:30'), findsOneWidget);
  });

  testWidgets('a double tap on Done logs one set, also when the list moves under the finger', (tester) async {
    Finder current() => find.byWidgetPredicate((w) => w is SetTick && w.current && !w.done);
    var moved = 0;
    for (var height = 600.0; height <= 840; height += 40) {
      await tester.runAsync(() async {
        if (live.workout != null) await live.discard();
        await live.start(
          await saveRoutine([
            item(bench, List.filled(4, planned(grams: 22500, reps: 10))),
            item(pulldown, List.filled(4, planned(grams: 45000, reps: 12))),
            item('dumbbell-curl', List.filled(4, planned(grams: 10000, reps: 10))),
          ]),
        );
      });
      await tester.show(const SizedBox());
      tester.view.physicalSize = Size(360, height);
      await tester.pumpWidget(MaterialApp(theme: AppTheme.dark, home: const LivePage()));
      await tester.answer();
      for (var sets = 1; sets <= 8; sets++) {
        final at = tester.getCenter(current());
        await tester.tapAt(at);
        // The second tap comes as soon as the first has been drawn, well inside the guard.
        for (var turn = 0; live.done < sets && turn < 100; turn++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
          await tester.pump(const Duration(milliseconds: 1));
        }
        await tester.pump(const Duration(milliseconds: 50));
        if (current().evaluate().isNotEmpty && (tester.getCenter(current()) - at).distance > 8) moved++;
        await tester.tapAt(at);
        await tester.answer();
        expect(live.done, sets, reason: '$height px, set $sets');
      }
    }
    expect(moved, greaterThan(0));
  });

  testWidgets('a double tap on Undo leaves the set undone, and a later tick logs it', (tester) async {
    await tester.open();
    await tester.hit(_tick());
    final undo = find.bySemanticsLabel('Dumbbell bench press, set 1 done, tap to undo');
    final at = tester.getCenter(undo);
    await tester.tapAt(at);
    await tester.answerQuickly(0);
    await tester.tapAt(at);
    await tester.answer();
    expect(live.done, 0);
    expect(live.workout!.rest, isNull);
    await tester.ready();
    await tester.hit(_tick());
    expect(live.done, 1);
  });

  testWidgets('just after a tick, a control that moved under the finger is not pressed', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.open(
      routine: () => saveRoutine([
        item(bench, [planned(grams: 22500, reps: 10)]),
        item(pulldown, List.filled(8, planned(grams: 45000, reps: 12))),
      ]),
    );
    final at = tester.getCenter(_tick());
    await tester.tapAt(at);
    await tester.answerQuickly(1);

    /// Scrolls until [finder] is level with the finger.
    Future<void> level(Finder finder) async {
      final list = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
      list.jumpTo(list.pixels + tester.getCenter(finder).dy - at.dy);
      await tester.pump();
    }

    final more = find.byTooltip('More, Lat pulldown');
    final reps = find.bySemanticsLabel('Lat pulldown, set 1, 12 reps, type a number');
    await level(more);
    expect((tester.getCenter(more) - at).distance, lessThan(40));
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(BottomSheet), findsNothing);
    // The edge of a number beside the ticks is as close.
    await level(reps);
    await tester.tapAt(Offset(tester.getRect(reps).right - 2, at.dy));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(NumberPad), findsNothing);
    // Well away from the finger, everything works at once.
    await tester.tap(find.bySemanticsLabel('Lat pulldown, set 1, 45 kg, type a number'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(NumberPad), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.answer();
    await tester.pump(const Duration(seconds: 1));

    // A screen reader taps nowhere, so nothing is in its way.
    await tester.runAsync(() => live.undo(live.benchSets.single.id));
    await tester.answer();
    await tester.ready();
    tester.state<ScrollableState>(find.byType(Scrollable).first).position.jumpTo(0);
    await tester.pump();
    await tester.tapAt(at);
    await tester.answerQuickly(1);
    await level(more);
    tester.semantics.tap(find.semantics.byPredicate((node) => node.tooltip == 'More, Lat pulldown'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(BottomSheet), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.answer();

    // And a moment later the same tap works.
    await tester.pump(const Duration(seconds: 1));
    await level(more);
    await tester.tapAt(at);
    await tester.answer();
    expect(find.byType(BottomSheet), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('an exercise too tall for the screen opens with its current set in the middle', (tester) async {
    Finder current() => find.byWidgetPredicate((w) => w is SetTick && w.current && !w.done);
    for (final (set, moves) in [(1, false), (8, true)]) {
      await tester.runAsync(() async {
        if (live.workout != null) await live.discard();
        await live.start(await saveRoutine([item(bench, List.filled(16, planned(grams: 22500, reps: 10)))]));
        await live.select(live.benchSets[set].id);
        live = newModel();
        await live.load();
      });
      await tester.pumpWidget(const SizedBox());
      await tester.show(const LivePage());
      await tester.pumpAndSettle();
      final list = tester.getRect(find.byType(ListView));
      final position = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
      if (moves) {
        expect(tester.getCenter(current()).dy, closeTo(list.center.dy, 40));
      } else {
        expect(position.pixels, 0, reason: 'set ${set + 1} could be seen already');
      }
    }
  });

  testWidgets('quick ticks on different rows and ticks by screen reader all count', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.open();
    await tester.tap(_tick(1));
    await tester.answerQuickly(1);
    await tester.tap(_tick(2));
    await tester.answerQuickly(2);
    tester.semantics.tap(find.semantics.byLabel(RegExp(', set 3 not done')));
    await tester.answerQuickly(3);
    semantics.dispose();
  });

  testWidgets('a tap just after Done does not skip the rest it started', (tester) async {
    await tester.open();
    await tester.tap(_tick());
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.tap(find.text('Skip'), warnIfMissed: false);
    await tester.answer();
    expect(live.restLeft, isNotNull);
  });

  testWidgets('rest counts from its end time; −15, +15, undo by tick and Skip', (tester) async {
    await tester.open();
    await tester.hit(_tick());
    clock += 38000;
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('0:52'), findsOneWidget);
    await tester.hit(find.text('−15'));
    expect(find.text('0:37'), findsOneWidget);
    await tester.hit(find.text('+15'));
    expect(find.text('0:52'), findsOneWidget);
    await tester.hit(find.bySemanticsLabel('Dumbbell bench press, set 1 done, tap to undo'));
    expect(live.done, 0);
    expect(find.text('Set 1 of 3'), findsOneWidget);

    await tester.hit(_tick());
    await tester.hit(find.text('Skip'));
    expect(find.text('Set 2 of 3'), findsOneWidget);

    await tester.hit(_tick(2));
    clock += 90000;
    await tester.pump(const Duration(milliseconds: 600));
    await tester.ready();
    expect(find.text('Set 3 of 3'), findsOneWidget);
  });

  testWidgets('steppers move 2.5 kg and 1 rep, and two fast taps move twice', (tester) async {
    await tester.open();
    await tester.step('kg', 'More');
    expect(live.benchSets[0].values.weightGrams, 25000);
    await tester.step('reps', 'Less');
    expect(live.benchSets[0].values.reps, 9);
    await tester.hit(find.text('25'));
    await tester.tap(find.bySemanticsLabel('More kg'));
    await tester.tap(find.bySemanticsLabel('More kg'));
    await tester.hit(find.text('OK'));
    expect(live.benchSets[0].values.weightGrams, 30000);
  });

  testWidgets('steppers move 5 lb', (tester) async {
    settings.value = const core.Settings(
      theme: core.Theme.system,
      pounds: true,
      miles: false,
      restS: 90,
      keepAwake: true,
      femaleBody: false,
      welcomed: true,
      pointedOut: false,
      noAlerts: false,
    );
    await tester.open(
      routine: () => saveRoutine([
        item(bench, [planned(grams: 45359, reps: 5)]),
      ]),
    );
    await tester.step('lb', 'More');
    expect(live.benchSets[0].values.weightGrams, 47627); // 105 lb
  });

  testWidgets('tapping a number opens our pad; a comma works and bad input keeps the old value', (tester) async {
    await tester.open();
    Future<void> type(String keys) async {
      await tester.tap(
        find.bySemanticsLabel(
          'Dumbbell bench press, set 1, ${live.benchSets[0].values.weightGrams! / 1000} kg, type a number',
        ),
      );
      await tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 5),
      );
      for (final key in keys.split('')) {
        await tester.tap(find.descendant(of: find.byType(NumberPad), matching: find.text(key)));
        await tester.pump();
      }
      await tester.hit(find.text('OK'));
      await tester.pump(const Duration(seconds: 1));
    }

    await type(',');
    expect(find.byType(NumberPad), findsOneWidget);
    await tester.hit(find.bySemanticsLabel('Delete'));
    await tester.hit(find.text('OK'));
    expect(live.benchSets[0].values.weightGrams, 22500);
    await type('');
    expect(live.benchSets[0].values.weightGrams, 22500);
    await type('27,5');
    expect(live.benchSets[0].values.weightGrams, 27500);
  });

  for (final (id, keys, old) in [('push-up', '0', '10'), ('treadmill-run', '1:99', '1:30')]) {
    testWidgets('invalid $keys stays open on Next until corrected', (tester) async {
      await tester.open(
        routine: () => saveRoutine([
          item(id, List.filled(2, id == 'push-up' ? planned(reps: 10) : planned(metres: 1000, seconds: 90))),
        ]),
      );
      await tester.hit(find.text(old).first);
      final pad = find.byType(NumberPad);
      for (final key in keys.split('')) {
        await tester.tap(find.descendant(of: pad, matching: find.text(key)));
        await tester.pump();
      }
      await tester.hit(find.text('Next'));
      expect(find.textContaining('Set 1, $keys'), findsOneWidget);
      expect(find.textContaining('Enter'), findsOneWidget);
      for (var i = 0; i < keys.length; i++) {
        await tester.tap(find.bySemanticsLabel('Delete'));
        await tester.pump();
      }
      await tester.hit(find.descendant(of: pad, matching: find.text('8')));
      await tester.hit(find.text('Next'));
      expect(find.textContaining('Set 2,'), findsOneWidget);
      final values = live.benchSets.first.values;
      expect(values.reps ?? values.durationS, 8);
    });
  }

  testWidgets('jumping to a set, adding and removing sets', (tester) async {
    await tester.open();
    await tester.hit(find.text('3').first);
    expect(find.text('Set 3 of 3'), findsOneWidget);
    await tester.hit(find.widgetWithText(SlantButton, 'Set').first);
    expect(live.benchSets, hasLength(4));
    await tester.hit(find.byTooltip(RegExp('^More, ')).first);
    await tester.hit(find.text('Remove set 3'));
    expect(live.benchSets, hasLength(3));

    await tester.ensureVisible(find.text('Lat pulldown')); // below the dock
    await tester.pump();
    await tester.hit(find.text('Lat pulldown'));
    expect(find.text('Set 1 of 1'), findsOneWidget);
  });

  testWidgets('exercises can be moved and removed; losing done sets asks first', (tester) async {
    await tester.open();
    await tester.hit(_tick());
    await tester.hit(find.text('Skip'));
    await tester.hit(find.byTooltip(RegExp('^More, ')).first);
    await tester.hit(find.text('Move down'));
    expect(live.workout!.exercises.first.exercise.id, pulldown);

    await tester.hit(find.byTooltip(RegExp('^More, ')).last);
    await tester.hit(find.text('Remove exercise'));
    expect(find.text('Its 1 done set is lost.'), findsOneWidget);
    await tester.hit(find.text('Keep it'));
    expect(live.workout!.exercises, hasLength(2));
    await tester.hit(find.byTooltip(RegExp('^More, ')).last);
    await tester.hit(find.text('Remove exercise'));
    await tester.hit(find.text('Remove'));
    expect(live.workout!.exercises.single.exercise.id, pulldown);
  });

  testWidgets('More explains Swap and Exercise details with icons and available alternatives', (tester) async {
    await tester.open(
      routine: () => saveRoutine([
        item(bench, [planned(grams: 22500, reps: 10)], alternatives: ['barbell-bench-press']),
      ]),
    );
    await tester.hit(find.byTooltip(RegExp('^More, ')));
    expect(find.text('Swap, machine is busy'), findsOneWidget);
    expect(find.text('Barbell bench press'), findsOneWidget);
    expect(find.text('3D, mistakes and your best'), findsOneWidget);
    for (final icon in [Icons.swap_horiz, Icons.play_arrow, Icons.delete_outline]) {
      expect(find.byIcon(icon), findsWidgets);
    }
    await tester.hit(find.text('Swap, machine is busy'));
    expect(find.text('Bench taken?'), findsOneWidget);
  });

  testWidgets('the Swap sheet lists alternatives before Choose another exercise', (tester) async {
    await tester.open(
      routine: () => saveRoutine([
        item(bench, [planned(grams: 22500, reps: 10)], alternatives: ['barbell-bench-press']),
      ]),
    );
    await tester.hit(find.text('Swap'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Bench taken?'), findsOneWidget);
    expect(find.text('Not done before'), findsOneWidget);
    final alternative = tester.getTopLeft(find.text('Barbell bench press'));
    expect(alternative.dy, lessThan(tester.getTopLeft(find.text('Choose another exercise')).dy));

    await tester.hit(find.text('Barbell bench press'));
    expect(live.workout!.exercises.single.exercise.id, 'barbell-bench-press');
  });

  testWidgets('when every set is done there is no Swap, only Finish workout', (tester) async {
    await tester.open(
      routine: () => saveRoutine([
        item(bench, [planned(grams: 22500, reps: 10)]),
      ]),
    );
    await tester.hit(_tick());
    expect(find.text('Swap'), findsNothing);
    expect(find.text('Finish workout'), findsOneWidget);
    expect(find.textContaining('All sets done in'), findsOneWidget);

    // Going back to a done set edits it.
    await tester.step('kg', 'More');
    expect(live.benchSets.single.values.weightGrams, 25000);
    expect(live.done, 1);
    await tester.hit(find.text('1').first);
    expect(find.text('Editing a finished set'), findsOneWidget);
    await tester.hit(find.text('Save change'));
    expect(find.text('Finish workout'), findsOneWidget);
  });

  testWidgets('an empty workout asks what comes first, and can be discarded without a question', (tester) async {
    await tester.runAsync(() => live.start(null));
    await tester.show(const LivePage());
    await tester.ready();
    expect(find.text('What are you doing first?'), findsOneWidget);
    expect(find.text('Next time, your weights will be waiting.'), findsOneWidget);
    expect(find.text('Add exercises'), findsOneWidget);
    expect(find.text('Finish'), findsNothing);
    await tester.hit(find.text('Discard'));
    expect(live.workout, null);
  });

  testWidgets('the first set of an exercise says so, and Done asks for the weight it lacks', (tester) async {
    await tester.open(
      routine: () => saveRoutine([
        item(bench, [planned(reps: 10), planned(reps: 10)]),
      ]),
    );
    expect(find.text('First time'), findsNWidgets(2));
    expect(find.text('–'), findsNWidgets(2));
    expect(find.text('10'), findsNWidgets(2));
    const tip = 'Pick a weight you could lift two more times at the end.';
    expect(find.text(tip), findsOneWidget);

    // Neither row can be ticked without a weight.
    for (final tick in [_tick(), _tick(2)]) {
      await tester.hit(tick);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(NumberPad), findsOneWidget);
      expect(live.done, 0);
      await tester.tapAt(const Offset(10, 10));
      await tester.answer();
      await tester.pump(const Duration(seconds: 1));
    }

    await tester.step('kg', 'More');
    expect(find.text(tip), findsOneWidget); // the second set still has none
    await tester.hit(_tick());
    expect(live.done, 1);
    expect(live.benchSets[0].values.weightGrams, 2500);
  });

  testWidgets('zero is a weight when it is typed or stepped to', (tester) async {
    await tester.open(
      routine: () => saveRoutine([
        item(bench, [planned(reps: 10)]),
      ]),
    );
    await tester.step('kg', 'Less');
    await tester.hit(_tick());
    expect(live.done, 1);
    expect(live.benchSets[0].values.weightGrams, 0);
  });

  testWidgets('a weight from the routine needs no tip, and an exercise done before is not new', (tester) async {
    await tester.open();
    expect(find.text('First time'), findsNWidgets(4));
    expect(find.textContaining('Pick a weight'), findsNothing);
    await tester.runAsync(() async {
      for (final set in live.benchSets) {
        await live.complete(set.id);
      }
      await live.finish(name: 'Upper', notes: '', endedMs: clock, updateRoutine: false);
    });
    await tester.pumpWidget(const SizedBox());
    await tester.open(
      routine: () => saveRoutine([
        item(bench, [planned(reps: 10)]),
      ]),
    );
    expect(find.text('First time'), findsNothing);
    expect(find.textContaining('Pick a weight'), findsNothing);
  });

  testWidgets('bodyweight exercises are ticked without a weight', (tester) async {
    await tester.open(
      routine: () => saveRoutine([
        item('push-up', [planned(reps: 10)]),
      ]),
    );
    expect(find.textContaining('Pick a weight'), findsNothing);
    await tester.hit(_tick());
    expect(live.done, 1);
  });

  testWidgets('dock fields follow the kind of exercise', (tester) async {
    await tester.runAsync(() async {
      final kinds = {
        core.Kind.weightReps: [Field.weight, Field.reps],
        core.Kind.bodyweightReps: [Field.reps],
        core.Kind.bodyweightAdded: [Field.weight, Field.reps],
        core.Kind.bodyweightAssisted: [Field.weight, Field.reps],
        core.Kind.duration: [Field.duration],
        core.Kind.distanceDuration: [Field.distance, Field.duration],
      };
      for (final MapEntry(key: kind, value: fields) in kinds.entries) {
        final made = await store.createExercise(
          new_: core.NewExercise(name: kind.name, kind: kind, muscle: 'Chest'),
        );
        expect(fieldsFor(made), fields);
      }
      final carry = await store.exercise(id: 'dumbbell-farmer-carry');
      expect(fieldsFor(carry), [Field.weight, Field.distance, Field.duration]);
    });
  });

  testWidgets('number pad input for times, reps and distances', (tester) async {
    await tester.runAsync(() async {
      final run = await store.exercise(id: 'treadmill-run');
      final time = Amount(run, Field.duration);
      expect(time.parse('1:30'), 90);
      expect(time.parse('90'), 90);
      for (final bad in ['', ':', '1:75', '0', '999999']) {
        expect(time.parse(bad), null, reason: bad);
      }
      expect(Amount(run, Field.distance).parse('2,5'), 2500);
      expect(Amount(run, Field.distance).parse('.'), null);
      expect(Amount(run, Field.reps).parse('0'), null);
      expect(Amount(run, Field.reps).parse('1000000'), null);
    });
  });

  testWidgets('the screen stays awake only while the page is open and the setting is on', (tester) async {
    await tester.open();
    expect(awake, [true]);
    await tester.pumpWidget(const SizedBox());
    expect(awake, [true, false]);

    awake.clear();
    settings.value = const core.Settings(
      theme: core.Theme.system,
      pounds: false,
      miles: false,
      restS: 90,
      keepAwake: false,
      femaleBody: false,
      welcomed: true,
      pointedOut: false,
      noAlerts: false,
    );
    await tester.show(const LivePage());
    await tester.pumpWidget(const SizedBox());
    expect(awake, isEmpty);
  });

  testWidgets('the running bar shows time, exercise and rest left, and opens the workout', (tester) async {
    await tester.show(const Scaffold(bottomNavigationBar: RunningBar()));
    expect(find.descendant(of: _bar(), matching: find.byType(Text)), findsNothing);
    await tester.runAsync(() async => live.start(await upper()));
    await tester.runAsync(() => live.complete(live.benchSets[0].id));
    clock += 65000;
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Upper 1:05'), findsOneWidget);
    expect(find.text('Dumbbell bench press'), findsOneWidget);
    expect(find.text('Rest 0:25'), findsOneWidget);
    expect(find.text('Discard'), findsNothing);

    await tester.tap(find.text('Upper 1:05'));
    await tester.answer();
    expect(find.byType(LivePage), findsOneWidget);
  });

  testWidgets('openWorkout starts from the routine and opens one page only', (tester) async {
    final routine = await tester.runAsync(upper);
    await tester.show(
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () {
              openWorkout(context, routineId: routine);
              openWorkout(context, routineId: routine);
            },
            child: const Text('Start'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Start'));
    await tester.answer();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(LivePage), findsOneWidget);
    expect(live.workout!.name, 'Upper');
    expect(live.error, null);
  });

  for (final dark in [true, false]) {
    testWidgets('200% text, long name, 142.5: nothing overflows and Done is on screen (dark: $dark)', (tester) async {
      await tester.open(
        textScale: 2,
        dark: dark,
        routine: () async {
          final long = await store.createExercise(
            new_: const core.NewExercise(
              name: 'Single arm incline dumbbell bench press with a long pause at the bottom',
              kind: core.Kind.weightReps,
              muscle: 'Chest',
            ),
          );
          return saveRoutine([
            item(long.id, [planned(grams: 142500, reps: 10), planned(grams: 142500, reps: 10)]),
            item(pulldown, [planned(grams: 45000, reps: 12)]),
          ]);
        },
      );
      expect(tester.takeException(), isNull);
      final done = tester.getRect(_tick());
      expect(done.top, greaterThan(0));
      expect(done.bottom, lessThanOrEqualTo(780));
      await tester.hit(_tick());
      expect(tester.takeException(), isNull);
      expect(tester.getRect(find.text('Skip')).bottom, lessThanOrEqualTo(780));
    });
  }

  testWidgets('a carry with three fields fits at 200% text', (tester) async {
    await tester.open(
      textScale: 2,
      routine: () => saveRoutine([
        item('dumbbell-farmer-carry', [planned(grams: 142500, seconds: 5400, metres: 12340)]),
      ]),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getRect(_tick()).bottom, lessThanOrEqualTo(780));
    for (final value in ['142.5', '1:30:00']) {
      final box = tester.renderObject<RenderBox>(find.text(value));
      final height = box.localToGlobal(Offset(0, box.size.height)).dy - box.localToGlobal(Offset.zero).dy;
      expect(height, closeTo(box.size.height, 0.01));
      expect(height, greaterThan(32));
    }
    await tester.ensureVisible(find.text('142.5'));
    await tester.pump();
    await tester.hit(find.text('142.5'));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  });

  testWidgets('every control of a set says which exercise it belongs to', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.open();
    for (final name in ['Dumbbell bench press', 'Lat pulldown']) {
      for (final label in [', set 1 not done', ', set 1, 10 reps', ', set 1, 12 reps']) {
        if (label.contains(name.startsWith('Lat') ? '10 reps' : '12 reps')) continue;
        expect(find.bySemanticsLabel(RegExp('^$name$label')), findsOneWidget, reason: '$name$label');
      }
      expect(find.byTooltip('More, $name'), findsOneWidget);
    }
    expect(find.bySemanticsLabel('Dumbbell bench press, select set 2'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('the buttons of the live workout carry their icons', (tester) async {
    await tester.open();
    for (final (label, icon) in [('Set', Icons.add), ('Swap', Icons.swap_horiz), ('Add exercise', Icons.add)]) {
      final button = find.widgetWithText(SlantButton, label);
      await tester.scrollUntilVisible(button.first, 100, scrollable: find.byType(Scrollable).first);
      expect(
        find.descendant(of: button.first, matching: find.byIcon(icon)),
        findsOneWidget,
        reason: label,
      );
    }
    expect(find.bySemanticsLabel('Add set, Lat pulldown'), findsOneWidget);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('the number pad says which exercise it is for, at ${scale}x', (tester) async {
      await tester.open(textScale: scale);
      await tester.ensureVisible(find.text('22.5').first);
      await tester.pump();
      await tester.hit(find.text('22.5').first);
      final name = find.descendant(of: find.byType(NumberPad), matching: find.text('Dumbbell bench press'));
      expect(name, findsOneWidget);
      expect(tester.widget<Text>(name).maxLines, scale == 1 ? 1 : null);
      expect(tester.widget<Text>(name).overflow, scale == 1 ? TextOverflow.ellipsis : null);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('targets are at least 48 px and labelled', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.open();
    tester.view.physicalSize = const Size(320, 780);
    await tester.pump();
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await tester.hit(_tick());
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    semantics.dispose();
  });

  // Loads the app's own font, which stays loaded: keep this test last.
  testWidgets('last time and its heading fit on one line in the app font', (tester) async {
    await tester.runAsync(() async {
      final font = File('assets/fonts/HankenGrotesk.ttf').readAsBytesSync();
      await (FontLoader('HankenGrotesk')..addFont(Future.value(ByteData.sublistView(font)))).load();
      final routine = await saveRoutine([
        item(bench, [planned(grams: 142500, reps: 12)]),
      ]);
      await live.start(routine);
      await live.complete(live.benchSets.single.id);
      await store.finishWorkout(name: 'Upper', notes: '', endedMs: clock + 1, updateRoutine: false);
      await live.start(routine);
    });
    await tester.show(const LivePage());
    for (final width in [360.0, 320.0]) {
      tester.view.physicalSize = Size(width, 780);
      await tester.pumpAndSettle();
      for (final words in ['Last time', '142.5 × 12']) {
        final box = tester.renderObject<RenderBox>(find.text(words));
        expect(box.size.height, lessThan(24), reason: '$words wraps at $width');
        expect(tester.getRect(find.text(words)).width, closeTo(box.size.width, 0.5), reason: '$words shrunk at $width');
      }
    }
  });
}
