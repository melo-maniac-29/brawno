import 'dart:async';
import 'dart:ui' as ui;

// The workout, one set at a time, and the rest between sets.
import 'package:fit_app/app.dart';
import 'package:fit_app/library/how.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' as core;
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/scene.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/workout/amount.dart';
import 'package:fit_app/workout/number_pad.dart';
import 'package:fit_app/workout/open_workout.dart';
import 'package:fit_app/workout/rest_page.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/live_page.dart';
import 'package:fit_app/workout/running_bar.dart';
import 'package:fit_app/workout/set_page.dart';
import 'package:fit_app/workout/workout_page.dart';
import 'package:fit_app/ui/sheet.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'live_support.dart';
import 'live_ui.dart';
import 'support.dart';

/// Bench press and pulldown, one set of each.
Future<int> pair() => saveRoutine([
  item(bench, [planned(grams: 22500, reps: 10)]),
  item(pulldown, [planned(grams: 45000, reps: 12)]),
]);

void main() {
  useLiveModel();

  testWidgets('what draws the running workout rests while another page covers it, and is right again after', (
    tester,
  ) async {
    await tester.runAsync(() => live.start(null));
    var drawn = 0;
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: LiveBuilder(
          elapsed: true,
          builder: (context) {
            drawn++;
            return Text('at ${live.elapsed.inSeconds}');
          },
        ),
      ),
    );
    clock += 1000;
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('at 1'), findsOneWidget);
    navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Text('over it')));
    await tester.pumpAndSettle();
    drawn = 0;
    clock += 5000;
    await tester.pump(const Duration(seconds: 5));
    expect(drawn, 0);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('at 6'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('without a countdown the clock draws nothing, and a rest is drawn to its end', (tester) async {
    await tester.open();
    var drawn = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: LiveBuilder(
          builder: (context) {
            drawn++;
            return Text('left ${live.restLeft?.inSeconds}');
          },
        ),
      ),
    );
    drawn = 0;
    clock += 5000;
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(drawn, 0);
    await tester.runAsync(() => live.complete(live.current!.$1.sets[live.current!.$2].id));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('left 90'), findsOneWidget);
    clock += 89000;
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('left 1'), findsOneWidget);
    clock += 1000;
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('left null'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('one tap on Done completes the prefilled set and starts the rest', (tester) async {
    await tester.open();
    expect(onSet('Set 1 of 3'), findsOneWidget);
    expect(find.text('1 of 2'), findsOneWidget);
    await tester.hit(done());
    expect(live.done, 1);
    // The very first rest says what it is, once.
    expect(find.text('Now rest. The sun shows how long.'), findsOneWidget);
    expect(find.text('Rest'), findsNothing);
    expect(find.text('1:30'), findsOneWidget);
    expect(find.text('Next, set 2 of 3'), findsOneWidget);
    expect(find.text('22.5 kg, 10 times'), findsOneWidget);
    expect(find.text('10 times'), findsOneWidget, reason: 'what was just done');
    await tester.hit(find.text('Skip rest'));
    expect(onSet('Set 2 of 3'), findsOneWidget);
    expect(number('22.5 kilograms'), findsOneWidget);
    expect(number('10 times'), findsOneWidget);
  });

  testWidgets('the sets are pills: what was lifted, the one in hand, those to come', (tester) async {
    await tester.open();
    Finder pill(String words) => find.descendant(of: find.byType(SetPills), matching: find.text(words));
    expect([pill('Set 1'), pill('Set 2'), pill('Set 3')].map((f) => f.evaluate().length), [1, 1, 1]);
    await tester.hit(done());
    await tester.hit(find.text('Skip rest'));
    expect(pill('22.5 x 10'), findsOneWidget);
    expect(pill('Set 1'), findsNothing);
    expect(pill('Set 2'), findsOneWidget);
  });

  for (final size in const [Size(390, 844), Size(360, 780)]) {
    testWidgets('the time stays on the sun from the start of a rest to its end ($size)', (tester) async {
      await tester.open(size: size);
      await tester.hit(done());
      for (final (passed, shown) in [(0, '1:30'), (45000, '0:45'), (44000, '0:01')]) {
        clock += passed;
        await tester.pump(const Duration(seconds: 1));
        final scene = find.byWidgetPredicate((w) => w is CustomPaint && w.painter is ScenePainter);
        final box = tester.getRect(scene);
        final digits = tester.getRect(find.text(shown)).shift(-box.topLeft);
        final pixels = await tester.runAsync(() async {
          final recorder = ui.PictureRecorder();
          (tester.widget<CustomPaint>(scene).painter! as ScenePainter).paint(Canvas(recorder), box.size);
          final image = await recorder.endRecording().toImage(box.width.ceil(), box.height.ceil());
          return (await image.toByteData())!;
        });
        // The line box has room above and below the digits themselves.
        final ink = digits.deflate(digits.height * 0.15);
        for (var y = ink.top; y < ink.bottom; y += 3) {
          for (var x = ink.left; x < ink.right; x += 3) {
            final at = (y.floor() * box.width.ceil() + x.floor()) * 4;
            final behind = Color.fromARGB(255, pixels!.getUint8(at), pixels.getUint8(at + 1), pixels.getUint8(at + 2));
            final light = behind.computeLuminance() + 0.05, dark = AppColors.dark.onHot.computeLuminance() + 0.05;
            expect(light / dark, greaterThanOrEqualTo(4.5), reason: '$shown at $x,$y on $behind');
          }
        }
        // And the heading stands clear above the sun.
        final (centre, radius) = ScenePainter.sun(Time.rest, box.size, Sunset.part(live.restLeft!, 90));
        expect(
          tester.getRect(find.text('Now rest. The sun shows how long.')).bottom - box.top,
          lessThan(centre.dy - radius),
        );
      }
    });
  }

  testWidgets('the second rest, and every rest of a second workout, needs no explaining', (tester) async {
    await tester.open();
    await tester.hit(done());
    await tester.hit(find.text('Skip rest'));
    await tester.hit(done());
    expect(find.text('Rest until the sun is down'), findsOneWidget);
    expect(find.textContaining('Now rest'), findsNothing);
    await tester.runAsync(() async {
      await live.finish(name: 'Upper', notes: '', endedMs: clock + 1000, updateRoutine: false);
      await live.start(await upper());
    });
    await tester.show(const SizedBox());
    await tester.show(const LivePage());
    await tester.ready();
    await tester.hit(done());
    expect(find.text('Rest until the sun is down'), findsOneWidget);
  });

  testWidgets('two fast taps on Done complete one set and keep the rest', (tester) async {
    await tester.open();
    await tester.tap(done());
    await tester.tap(done(), warnIfMissed: false);
    await tester.answer();
    expect(live.done, 1);
    expect(find.text('1:30'), findsOneWidget);
  });

  testWidgets('a double tap on Done logs one set, also without a rest', (tester) async {
    await tester.open(routine: () => upper(rest: 0));
    final at = tester.getCenter(done());
    await tester.tapAt(at);
    await tester.answerQuickly(1);
    await tester.tapAt(at);
    await tester.answer();
    expect(live.done, 1);
    expect(onSet('Set 2 of 3'), findsOneWidget);
  });

  testWidgets('a tap just after Done does not skip the rest it started', (tester) async {
    await tester.open();
    await tester.tap(done());
    await tester.answerQuickly(1);
    await tester.tap(find.text('Skip rest'), warnIfMissed: false);
    await tester.answer();
    expect(live.restLeft, isNotNull);
  });

  testWidgets('a finished set can be edited, and the rest runs on', (tester) async {
    await tester.open();
    await tester.hit(done());
    final next = live.benchSets[1].id;
    final ends = live.workout!.rest!.endsAtMs;
    await tester.hit(find.bySemanticsLabel('Fewer times'));
    expect(live.benchSets.first.values.reps, 9);
    expect(live.benchSets.first.doneAtMs, isNotNull);
    expect(live.workout!.currentSet, next);
    expect(live.workout!.rest!.endsAtMs, ends);
    expect(alert.at, ends);

    // And later, from the sheet of the sets.
    await tester.hit(find.text('Skip rest'));
    await tester.hit(marks());
    await tester.hit(find.text('done'));
    expect(find.text('You did this set. Change it, then Save.'), findsOneWidget);
    expect(done(), findsNothing);
    await tester.hit(find.bySemanticsLabel('More times'));
    await tester.hit(find.text('Save'));
    expect(live.benchSets.first.values.reps, 10);
    expect(live.workout!.currentSet, next, reason: 'back where one was');
    expect(live.done, 1);
  });

  testWidgets('after a corrected set one is back where one was, and the rest goes on', (tester) async {
    await tester.open(
      routine: () => saveRoutine([
        item(bench, [planned(grams: 22500, reps: 10)]),
        item(pulldown, List.filled(2, planned(grams: 45000, reps: 12))),
        item('dumbbell-curl', List.filled(2, planned(grams: 10000, reps: 10))),
      ]),
    );
    await tester.hit(done());
    final ends = live.workout!.rest!.endsAtMs;
    final exercises = live.workout!.exercises;
    Future<void> to(int i) async {
      await tester.seeAll();
      await tester.hit(find.text(listName(exercises[i].exercise)).last);
    }

    // Past the pulldown to the curls, and from there to put the bench press right.
    await to(2);
    final there = live.workout!.currentSet;
    await to(0);
    await tester.hit(find.text('Save'));
    expect(live.workout!.currentSet, there);
    expect(live.workout!.rest!.endsAtMs, ends);
    expect(alert.at, ends);
    expect(find.text('Skip rest'), findsOneWidget);
  });

  testWidgets('the banner is kept back only while the workout page is in front', (tester) async {
    await tester.open();
    await tester.hit(done());
    expect(alert.quiet, true);
    // The screen goes off, or another app comes in front.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.answer();
    expect(alert.quiet, false);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.answer();
    expect(alert.quiet, true);
    // Another page over it, and then none of the workout.
    final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
    unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold())));
    await tester.pumpAndSettle();
    await tester.answer();
    expect(alert.quiet, false);
    navigator.pop();
    await tester.pumpAndSettle();
    await tester.answer();
    expect(alert.quiet, true);
    await tester.pumpWidget(const SizedBox());
    await tester.answer();
    expect(alert.quiet, false);
  });

  testWidgets('the alert names the set as the page does, also while another is corrected', (tester) async {
    await tester.open();
    await tester.hit(done());
    expect(alert.log.last, endsWith('Dumbbell press, set 2 of 3'));
    await tester.hit(find.text('Skip rest'));
    await tester.hit(done());
    // Over to the set rows while that rest runs, by way of the whole workout.
    await tester.seeAll();
    await tester.hit(find.text(listName(live.workout!.exercises.first.exercise)).last);
    await tester.hit(marks());
    await tester.hit(find.text('done').first);
    expect(alert.log.last, endsWith('Dumbbell press, set 3 of 3'));
  });

  testWidgets('opened long after the rest ran out, the phone does not buzz', (tester) async {
    var buzzes = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate' && call.arguments == null) buzzes++;
      return null;
    });
    await tester.open();
    await tester.hit(done());
    buzzes = 0;
    // Away, and back ten minutes after its end.
    clock += 690000;
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Rest is over'), findsOneWidget);
    expect(buzzes, 0);
  });

  testWidgets('a clock put back does not make the rest longer than it was set', (tester) async {
    await tester.open();
    await tester.hit(done());
    clock -= 3600000;
    await tester.pump(const Duration(milliseconds: 600));
    await tester.answer();
    expect(find.text('1:30'), findsOneWidget);
    expect(alert.at, clock + 90000);
    // And it goes on counting.
    clock += 30000;
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('1:00'), findsOneWidget);
  });

  testWidgets('Done is said, and the rest it starts, in one announcement', (tester) async {
    final said = <String>[];
    tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler(SystemChannels.accessibility, (message) async {
      final map = message! as Map;
      if (map['type'] == 'announce') said.add((map['data'] as Map)['message'] as String);
      return null;
    });
    await tester.open();
    await tester.hit(done());
    expect(said, ['Done. Rest, 1 minute 30 seconds.']);
    said.clear();
    await tester.hit(find.text('Skip rest'));
    // And where no rest follows.
    await tester.runAsync(() async {
      await live.discard();
      await live.start(await upper(rest: 0));
    });
    await tester.answer();
    await tester.ready();
    said.clear();
    await tester.hit(done());
    expect(said, ['Done.']);
  });

  testWidgets('a warm-up gone back to after all else shows its set, not the end', (tester) async {
    await tester.open(
      routine: () => saveRoutine([
        const core.RoutineExercise(
          section: core.Section.warmUp,
          exerciseId: pulldown,
          notes: '',
          sets: [
            core.PlannedSet(setType: core.SetType.normal, target: core.Values(weightGrams: 10000, reps: 10), restS: 0),
          ],
          alternatives: [],
        ),
        item(bench, [planned(grams: 22500, reps: 10, rest: 0)]),
      ]),
    );
    await tester.hit(done());
    await tester.runAsync(() => live.undo(live.benchSets.first.id));
    await tester.runAsync(() => live.complete(live.workout!.exercises.last.sets.first.id));
    await tester.runAsync(() => live.select(live.benchSets.first.id));
    await tester.answer();
    await tester.ready();
    expect(find.textContaining('All done'), findsNothing);
    expect(done(), findsOneWidget);
  });

  testWidgets('a set without reps asks for them', (tester) async {
    await tester.open(
      routine: () => saveRoutine([
        item(bench, [planned(grams: 20000)]),
      ]),
    );
    await tester.hit(done());
    expect(find.byType(NumberPad), findsOneWidget);
    expect(find.text('Enter the reps first'), findsNothing);
    expect(live.done, 0);
  });

  testWidgets('a weight just tapped counts, before the page shows it', (tester) async {
    await tester.open(
      routine: () => saveRoutine([
        item(bench, [planned(reps: 10)]),
      ]),
    );
    // No finger gets here: until the weight is in, the button asks for one. So it is called.
    final page = tester.state(find.byType(LivePage)) as WorkoutActions;
    final row = live.workout!.exercises.first;
    await tester.runAsync(() async {
      page.step(row, 0, Field.weight, 1);
      page.done(row, 0);
    });
    await tester.answer();
    expect(find.byType(NumberPad), findsNothing);
    expect(live.done, 1);
  });

  testWidgets('the weight of a warm-up set is not that of the sets after it', (tester) async {
    core.PlannedSet blank(core.SetType type) =>
        core.PlannedSet(setType: type, target: const core.Values(reps: 10), restS: 0);
    await tester.open(
      routine: () => saveRoutine([
        item(bench, [blank(core.SetType.warmUp), blank(core.SetType.normal), blank(core.SetType.normal)]),
      ]),
    );
    Future<void> choose() async {
      await tester.hit(find.widgetWithText(BigButton, 'Choose a weight'));
      await tester.hit(find.descendant(of: find.byType(NumberPad), matching: find.bySemanticsLabel('More kg')));
      await tester.hit(find.text('OK'));
    }

    await choose();
    expect([for (final set in live.benchSets) set.values.weightGrams], [1000, null, null]);
    await tester.hit(done());
    // Asked again, for the sets that count.
    await choose();
    expect([for (final set in live.benchSets) set.values.weightGrams], [1000, 1000, 1000]);
  });

  testWidgets('a done set can be taken back, long after', (tester) async {
    await tester.open(routine: () => upper(rest: 0));
    await tester.hit(done());
    await tester.hit(done());
    await tester.hit(marks());
    await tester.hit(find.text('done').first);
    await tester.hit(find.text('Mark as not done'));
    expect(live.benchSets.first.doneAtMs, isNull);
    expect(live.benchSets[1].doneAtMs, isNotNull);
  });

  testWidgets('Undo takes back the set just done, until something else is tapped', (tester) async {
    await tester.open();
    await tester.hit(done());
    expect(find.text('Undo'), findsOneWidget);
    await tester.hit(find.text('Skip rest'));
    await tester.hit(find.text('Undo'));
    expect(live.done, 0);
    expect(onSet('Set 1 of 3'), findsOneWidget);

    await tester.hit(done());
    await tester.hit(find.text('Skip rest'));
    await tester.hit(find.bySemanticsLabel('More weight'));
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('the last set can be undone too', (tester) async {
    await tester.open(
      routine: () => saveRoutine([
        item(bench, [planned(grams: 22500, reps: 10)]),
      ]),
    );
    await tester.hit(done());
    expect(find.text('All done'), findsOneWidget);
    expect(find.text('1 set in 1 min'), findsOneWidget);
    expect(find.widgetWithText(BigButton, 'Finish'), findsOneWidget);
    expect(find.text('Add an exercise'), findsOneWidget);
    await tester.hit(find.text('Undo'));
    expect(live.done, 0);
    expect(done(), findsOneWidget);
  });

  testWidgets('two exercises in turn: go to the other, and the page follows by itself', (tester) async {
    await tester.open(
      routine: () => saveRoutine([
        item(bench, List.filled(2, planned(grams: 22500, reps: 10))),
        item(pulldown, List.filled(2, planned(grams: 45000, reps: 12))),
      ]),
    );
    await tester.hit(done());
    await tester.hit(find.textContaining('or ', findRichText: true));
    // The rest runs on, as a line under the header.
    expect(find.text('Lat pulldown'), findsOneWidget);
    expect(find.textContaining('Rest 1:'), findsOneWidget);
    // The words sit in the middle of their bar.
    final words = find.textContaining('Rest 1:');
    final bar = find.ancestor(of: words, matching: find.byType(Container)).first;
    expect(tester.getCenter(words).dy, moreOrLessEquals(tester.getCenter(bar).dy, epsilon: 1));
    await tester.hit(done());
    expect(find.text('Next'), findsOneWidget, reason: 'the other one again');
    expect(find.text('Dumbbell press'), findsOneWidget);
    await tester.hit(find.text('Skip rest'));
    expect(onSet('Set 2 of 2'), findsOneWidget);
    await tester.hit(done());
    expect(find.text('Lat pulldown'), findsOneWidget);
  });

  testWidgets('the rest line makes the rest large again', (tester) async {
    await tester.open();
    await tester.hit(done());
    await tester.hit(find.textContaining('or ', findRichText: true));
    await tester.hit(find.textContaining('Rest 1:'));
    expect(find.text('Skip rest'), findsOneWidget);
  });

  testWidgets('the whole workout counts working sets, as the set page does', (tester) async {
    await tester.open(
      routine: () => saveRoutine([
        item(bench, [
          const core.PlannedSet(
            setType: core.SetType.warmUp,
            target: core.Values(weightGrams: 10000, reps: 10),
            restS: 0,
          ),
          planned(grams: 22500, reps: 10, rest: 0),
          planned(grams: 22500, reps: 10, rest: 0),
        ]),
      ]),
    );
    await tester.seeAll();
    expect(find.text('warm-up set'), findsOneWidget);
    await tester.tapAt(const Offset(20, 8));
    await tester.answer();
    await tester.pump(const Duration(seconds: 1));
    await tester.hit(done());
    await tester.seeAll();
    expect(find.text('set 1 of 2'), findsOneWidget);
  });

  testWidgets('rest counts from its end time, and 30 seconds more can be had', (tester) async {
    await tester.open();
    await tester.hit(done());
    clock += 38000;
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('0:52'), findsOneWidget);
    await tester.hit(find.text('30 seconds more'));
    expect(find.text('1:22'), findsOneWidget);
    expect(live.workout!.rest!.fullS, 120);
    await tester.hit(find.text('Skip rest'));
    expect(live.workout!.rest, isNull);
    expect(alert.at, isNull);
  });

  testWidgets('at 0:00 the phone buzzes twice, the set comes up and taps wait', (tester) async {
    var buzzes = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate' && call.arguments == null) buzzes++;
      return null;
    });
    final said = <String>[];
    tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler(SystemChannels.accessibility, (message) async {
      final map = message! as Map;
      if (map['type'] == 'announce') said.add((map['data'] as Map)['message'] as String);
      return null;
    });
    await tester.open();
    await tester.hit(done());
    buzzes = 0;
    said.clear();
    clock += 90000;
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Rest is over'), findsOneWidget);
    expect(find.text('30 seconds more'), findsOneWidget);
    expect(onSet('Set 2 of 3'), findsOneWidget);
    // A finger on its way to "+30 s" does not do the set.
    await tester.tap(done(), warnIfMissed: false);
    await tester.answer();
    expect(live.done, 1);
    expect(buzzes, 2);
    expect(said, ['Rest is over. Dumbbell bench press, set 2 of 3, 22.5 kilograms, 10 times.']);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.hit(find.text('30 seconds more'));
    expect(find.text('0:30'), findsOneWidget);
    clock += 30000;
    await tester.pump(const Duration(milliseconds: 600));
    await tester.ready();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.hit(done());
    expect(live.done, 2);
  });

  testWidgets('back after the rest ran out, the page says so', (tester) async {
    await tester.runAsync(() async {
      await live.start(await upper());
      await live.complete(live.benchSets.first.id);
    });
    clock += 600000;
    await tester.show(const LivePage());
    await tester.ready();
    expect(find.text('Rest is over'), findsOneWidget);
    await tester.hit(done());
    expect(live.done, 2);
  });

  testWidgets('steps of 2.5 kg and 1 time, and two fast taps move twice', (tester) async {
    await tester.open();
    await tester.hit(find.bySemanticsLabel('More weight'));
    expect(live.benchSets[0].values.weightGrams, 25000);
    await tester.hit(find.bySemanticsLabel('Fewer times'));
    expect(live.benchSets[0].values.reps, 9);
    await tester.tap(find.bySemanticsLabel('More weight'));
    await tester.tap(find.bySemanticsLabel('More weight'));
    await tester.answer();
    expect(live.benchSets[0].values.weightGrams, 30000);
  });

  testWidgets('steps of 5 lb', (tester) async {
    await tester.runAsync(() => changeSettings(settings.value.change(pounds: true)));
    await tester.open(
      routine: () => saveRoutine([
        item(bench, [planned(grams: 45359, reps: 5)]),
      ]),
    );
    await tester.hit(find.bySemanticsLabel('More weight'));
    expect(live.benchSets[0].values.weightGrams, 47627); // 105 lb
  });

  testWidgets('light weights go by 1 kg', (tester) async {
    await tester.open(
      routine: () => saveRoutine([
        item(bench, [planned(grams: 10000, reps: 10)]),
      ]),
    );
    await tester.hit(find.bySemanticsLabel('Less weight'));
    expect(live.benchSets[0].values.weightGrams, 9000);
    await tester.hit(find.bySemanticsLabel('More weight'));
    await tester.hit(find.bySemanticsLabel('More weight'));
    expect(live.benchSets[0].values.weightGrams, 12500);
  });

  group('the steps of weight', () {
    Finder typed(String unit) => find.bySemanticsLabel(RegExp('$unit, type a number\$'));
    Finder inPad(Finder finder) => find.descendant(of: find.byType(NumberPad), matching: finder);
    Finder choice(String says) => inPad(find.bySemanticsLabel('Steps of $says'));

    testWidgets('are chosen on the pad, where the number stays, and kept', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.open();
      await tester.hit(typed('kilograms'));
      expect(choice('5 kg'), findsNothing);
      await tester.hit(inPad(find.text('Steps of 2.5 kg')));
      expect(inPad(find.text('Steps for this exercise')), findsOneWidget);
      for (final step in ['1', '2', '2.5', '5', '7', '10']) {
        final size = tester.getSize(choice('$step kg'));
        expect(size.width, greaterThanOrEqualTo(48), reason: step);
        expect(size.height, greaterThanOrEqualTo(48), reason: step);
      }
      expect(tester.getSemantics(choice('2.5 kg')), isSemantics(isSelected: true, isButton: true));
      // All six in one row.
      expect(tester.getTopLeft(choice('10 kg')).dy, tester.getTopLeft(choice('1 kg')).dy);
      await tester.hit(choice('5 kg'));
      expect(inPad(find.text('Steps of 5 kg')), findsOneWidget);
      expect(choice('1 kg'), findsNothing);
      expect(live.benchSets[0].values.weightGrams, 22500);
      // The pad's own plus and minus go by it, and so do those of the page.
      await tester.hit(inPad(find.bySemanticsLabel('More kg')));
      await tester.hit(inPad(find.text('OK')));
      expect(live.benchSets[0].values.weightGrams, 27500);
      await tester.hit(find.bySemanticsLabel('Less weight'));
      expect(live.benchSets[0].values.weightGrams, 22500);
      expect(settings.value.weightSteps, {bench: 5000});
      semantics.dispose();
    });

    testWidgets('are in pounds for who lifts in pounds', (tester) async {
      await tester.runAsync(() => changeSettings(settings.value.change(pounds: true)));
      await tester.open(
        routine: () => saveRoutine([
          item(bench, [planned(grams: 45359, reps: 5)]),
        ]),
      );
      await tester.hit(typed('pounds'));
      await tester.hit(inPad(find.text('Steps of 5 lb')));
      for (final step in ['1', '2.5', '5', '10', '15', '20']) {
        expect(choice('$step lb'), findsOneWidget, reason: step);
      }
      await tester.hit(choice('10 lb'));
      await tester.hit(inPad(find.bySemanticsLabel('More lb')));
      await tester.hit(inPad(find.text('OK')));
      expect(live.benchSets[0].values.weightGrams, 49895); // 110 lb
    });

    testWidgets('are not offered for reps, or while the first weight is chosen', (tester) async {
      await tester.open(
        routine: () => saveRoutine([
          item(bench, [planned(reps: 10)]),
        ]),
      );
      await tester.hit(find.widgetWithText(BigButton, 'Choose a weight'));
      expect(inPad(find.textContaining('Steps of')), findsNothing);
      await tester.hit(inPad(find.bySemanticsLabel('More kg')));
      await tester.hit(inPad(find.text('OK')));
      await tester.hit(typed('times'));
      expect(inPad(find.textContaining('Steps of')), findsNothing);
    });

    testWidgets('stand three in a row when the words are large', (tester) async {
      await tester.open(textScale: 2, size: const Size(320, 568));
      await tester.hit(typed('kilograms'));
      await tester.hit(inPad(find.text('Steps of 2.5 kg')));
      expect(tester.getTopLeft(choice('2.5 kg')).dy, tester.getTopLeft(choice('1 kg')).dy);
      expect(tester.getTopLeft(choice('5 kg')).dy, greaterThan(tester.getTopLeft(choice('1 kg')).dy));
      await tester.hit(choice('7 kg'));
      expect(inPad(find.text('Steps of 7 kg')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('the pad says which set it is for, takes a comma and keeps the old value at bad input', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('de');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await tester.open();
    Future<void> type(String keys) async {
      await tester.hit(find.bySemanticsLabel(RegExp(r'kilograms, type a number$')));
      expect(find.text('Dumbbell press, set 1 of 3'), findsOneWidget);
      for (final key in keys.split('')) {
        await tester.tap(find.descendant(of: find.byType(NumberPad), matching: find.text(key)));
        await tester.pump();
      }
      await tester.hit(find.text('OK'));
    }

    await type(',');
    expect(find.byType(NumberPad), findsOneWidget);
    expect(find.textContaining('Type a number in'), findsOneWidget);
    await tester.hit(find.bySemanticsLabel('Delete'));
    await tester.hit(find.text('OK'));
    expect(live.benchSets[0].values.weightGrams, 22500);
    await type('');
    expect(live.benchSets[0].values.weightGrams, 22500);
    await type('27,5');
    expect(live.benchSets[0].values.weightGrams, 27500);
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

  testWidgets('the fields follow the kind of exercise', (tester) async {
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

  testWidgets('the first weight is chosen once, for every set of the exercise', (tester) async {
    await tester.open(
      routine: () => saveRoutine([
        item(bench, [planned(reps: 10), planned(reps: 10)]),
      ]),
    );
    // The same page: the weight's place asks, and times stands where it always does.
    expect(find.text('one you could lift 12 times'), findsOneWidget);
    expect(number('10 times'), findsOneWidget);
    expect(find.bySemanticsLabel('More times'), findsOneWidget);
    expect(find.bySemanticsLabel('Choose a weight, one you could lift 12 times'), findsOneWidget);
    expect(done(), findsNothing);
    await tester.hit(find.bySemanticsLabel('Choose a weight, one you could lift 12 times'));
    expect(find.textContaining('Stop while you could still do 2 more.', findRichText: true), findsOneWidget);
    await tester.hit(find.bySemanticsLabel('More kg'));
    await tester.hit(find.text('OK'));
    expect([for (final set in live.benchSets) set.values.weightGrams], [1000, 1000]);
    await tester.hit(done());
    expect(live.done, 1);
  });

  testWidgets('a warm-up asks for a light weight, not one near the limit', (tester) async {
    await tester.open(
      routine: () => saveRoutine([
        item(bench, [
          const core.PlannedSet(setType: core.SetType.warmUp, target: core.Values(reps: 8), restS: 0),
          planned(reps: 10),
        ]),
      ]),
    );
    expect(find.text('Choose a light weight'), findsOneWidget);
    expect(find.text('about half of what you will lift'), findsOneWidget);
    expect(find.textContaining('could lift'), findsNothing);
    await tester.hit(find.widgetWithText(BigButton, 'Choose a weight'));
    expect(find.textContaining('About half of what you will lift.', findRichText: true), findsOneWidget);
    expect(find.textContaining('could still do', findRichText: true), findsNothing);
  });

  testWidgets('zero is a weight when it is typed', (tester) async {
    await tester.open(
      routine: () => saveRoutine([
        item(bench, [planned(reps: 10)]),
      ]),
    );
    await tester.hit(find.widgetWithText(BigButton, 'Choose a weight'));
    await tester.hit(find.descendant(of: find.byType(NumberPad), matching: find.text('0')).last);
    await tester.hit(find.text('OK'));
    await tester.hit(done());
    expect(live.done, 1);
    expect(live.benchSets[0].values.weightGrams, 0);
  });

  testWidgets('body weight asks for none', (tester) async {
    await tester.open(
      routine: () => saveRoutine([
        item('push-up', [planned(reps: 10), planned(reps: 10)]),
      ]),
    );
    expect(find.text('Body weight.'), findsOneWidget);
    expect(find.text('Another exercise'), findsOneWidget, reason: 'no machine to be taken');
    await tester.hit(done());
    expect(live.done, 1);
  });

  testWidgets('each kind of set says what it is', (tester) async {
    await tester.open(
      routine: () => saveRoutine([
        item('dumbbell-curl', [
          for (final type in [core.SetType.warmUp, core.SetType.drop, core.SetType.failure])
            core.PlannedSet(setType: type, target: const core.Values(weightGrams: 10000, reps: 10), restS: 0),
        ]),
      ]),
    );
    expect(onSet('Warm-up set'), findsOneWidget);
    expect(find.text('Easy and slow. It only wakes the muscles.'), findsOneWidget);
    await tester.hit(done());
    expect(onSet('Set 1 of 2, lighter set'), findsOneWidget);
    expect(find.text('Straight on, without rest.'), findsOneWidget);
    await tester.hit(done());
    expect(onSet('Set 2 of 2, all you can'), findsOneWidget);
    expect(find.text('As many as you can with good form.'), findsOneWidget);
  });

  testWidgets('what was done last time, and why more is offered', (tester) async {
    await tester.runAsync(() async {
      final id = await saveRoutine([
        item(bench, [
          const core.PlannedSet(setType: core.SetType.normal, target: core.Values(reps: 8), repsMax: 10, restS: 0),
        ]),
      ]);
      await live.start(id);
      await live.setValues(live.benchSets.single.id, (v) => v.change(grams: 45000, reps: 10));
      await live.complete(live.benchSets.single.id);
      await live.finish(name: 'Upper', notes: '', endedMs: clock + 1, updateRoutine: false);
      await live.start(id);
    });
    await tester.show(const LivePage());
    await tester.ready();
    // Last time stands beside each number, not in a line of its own.
    expect(find.textContaining('Last time'), findsNothing);
    expect(find.text('was 45'), findsOneWidget);
    expect(find.text('was 10'), findsOneWidget);
    expect(find.text('10 every time. Try 2.5 kg more.'), findsOneWidget);
    expect(number('47.5 kilograms'), findsOneWidget);
  });

  testWidgets('a time is counted down, one side and then the other, and never counted alone', (tester) async {
    await tester.open(
      routine: () async {
        final plank = await store.createExercise(
          new_: const core.NewExercise(name: 'Side plank', kind: core.Kind.duration, muscle: 'Core'),
        );
        return saveRoutine([
          item(plank.id, [planned(seconds: 30, rest: 0), planned(seconds: 30, rest: 0)]),
        ]);
      },
    );
    await tester.hit(find.widgetWithText(BigButton, 'Start'));
    expect(find.text('0:30'), findsOneWidget);
    expect(alert.log.last, '${clock + 30000} Side plank, set 1 of 2');
    clock += 12000;
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('0:18'), findsOneWidget);
    expect(find.text('Next, set 2 of 2.'), findsOneWidget);
    expect(tester.widget<Scene>(find.byType(Scene)).progress, closeTo(0.32, 0.001), reason: 'the sun has come up');
    await tester.hit(find.text('Start over'));
    expect(live.done, 0);
    expect(alert.at, isNull);

    await tester.hit(find.widgetWithText(BigButton, 'Start'));
    // Also with the app closed by the phone meanwhile.
    await tester.pumpWidget(const SizedBox());
    live = newModel();
    await tester.runAsync(live.load);
    clock += 31000;
    await tester.show(const LivePage());
    await tester.ready();
    expect(find.text('Time is up'), findsOneWidget);
    await tester.hit(find.widgetWithText(BigButton, 'Done'));
    expect(live.done, 1);
  });

  Future<int> treadmill() => saveRoutine([
    item('treadmill-run', [planned(seconds: 300, rest: 0), planned(seconds: 300, rest: 0)]),
  ]);

  int? stored() => live.workout!.exercises.single.sets.first.values.durationS?.toInt();

  Future<void> pass(WidgetTester tester, int seconds) async {
    clock += seconds * 1000;
    await tester.pump(const Duration(milliseconds: 600));
    await tester.ready();
  }

  testWidgets('That is enough stores the time that really passed, and Undo brings the set back', (tester) async {
    await tester.open(routine: treadmill);
    await tester.hit(find.widgetWithText(BigButton, 'Start'));
    // A slip of the finger: nothing to keep yet.
    await pass(tester, 3);
    expect(find.text('Stop'), findsOneWidget);
    expect(find.text('That is enough'), findsNothing);
    // The phone closes in the middle; the count goes on from the same start.
    await tester.pumpWidget(const SizedBox());
    live = newModel();
    await tester.runAsync(live.load);
    await tester.show(const LivePage());
    await tester.ready();
    await pass(tester, 72);
    expect(find.text('3:45'), findsOneWidget);
    expect(find.text('Stop'), findsNothing);
    await tester.hit(find.widgetWithText(BigButton, 'That is enough'));
    expect((live.done, stored()), (1, 75));
    await tester.hit(find.text('Undo'));
    expect((live.done, stored()), (0, 300));
  });

  testWidgets('a hold on two sides ended early asks for the same on the other side', (tester) async {
    await tester.open(
      routine: () => saveRoutine([
        item('elbow-side-plank', [planned(seconds: 40, rest: 0), planned(seconds: 40, rest: 0)]),
      ]),
    );
    await tester.hit(find.widgetWithText(BigButton, 'Start'));
    await pass(tester, 25);
    await tester.hit(find.widgetWithText(BigButton, 'That is enough'));
    expect(find.text('Change sides'), findsOneWidget);
    expect((live.done, alert.at), (0, null));
    await tester.hit(find.widgetWithText(BigButton, 'Start second side'));
    expect(find.text('0:25'), findsOneWidget);
    // The second side ends earlier still: the shorter one is what is kept.
    await pass(tester, 20);
    await tester.hit(find.widgetWithText(BigButton, 'That is enough'));
    expect((live.done, stored()), (1, 20));
    await tester.hit(find.text('Undo'));
    expect((live.done, stored()), (0, 40));
  });

  testWidgets('the other side follows the first', (tester) async {
    await tester.open(
      routine: () => saveRoutine([
        item('elbow-side-plank', [planned(seconds: 20, rest: 0)]),
      ]),
    );
    expect(live.workout!.exercises.single.exercise.kind, core.Kind.duration);
    await tester.hit(find.widgetWithText(BigButton, 'Start'));
    expect(find.text('Next, the second side.'), findsOneWidget);
    clock += 20000;
    await tester.pump(const Duration(milliseconds: 600));
    await tester.ready();
    expect(find.text('Change sides'), findsOneWidget);
    await tester.hit(find.widgetWithText(BigButton, 'Start second side'));
    expect(find.textContaining('second side'), findsWidgets);
    clock += 20000;
    await tester.pump(const Duration(milliseconds: 600));
    await tester.ready();
    expect(find.text('Time is up'), findsOneWidget);
    expect(live.done, 0);
  });

  testWidgets('a time counted already needs no clock', (tester) async {
    await tester.open(
      routine: () => saveRoutine([
        item(bench, [planned(grams: 1000, reps: 1)]),
      ]),
    );
    await tester.runAsync(() async {
      await live.discard();
      final made = await store.createExercise(
        new_: const core.NewExercise(name: 'Plank', kind: core.Kind.duration, muscle: 'Core'),
      );
      await live.start(
        await saveRoutine([
          item(made.id, [planned(seconds: 30, rest: 0)]),
        ], name: 'Core'),
      );
    });
    await tester.answer();
    await tester.ready();
    await tester.hit(find.text('I did this one'));
    expect(live.done, 1);
  });

  testWidgets('the screen stays awake only while the page is open and the setting is on', (tester) async {
    await tester.pumpWidget(const SizedBox());
    awake.clear();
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
      noAlerts: false,
      weightSteps: {},
    );
    await tester.show(const LivePage());
    await tester.pumpWidget(const SizedBox());
    expect(awake, isEmpty);
  });

  testWidgets('the running bar shows time, exercise and rest left, and opens the workout', (tester) async {
    await tester.show(const Scaffold(bottomNavigationBar: RunningBar()));
    expect(find.descendant(of: find.byType(RunningBar), matching: find.byType(Text)), findsNothing);
    await tester.runAsync(() async => live.start(await upper()));
    await tester.runAsync(() => live.complete(live.benchSets[0].id));
    clock += 65000;
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Upper 1:05'), findsOneWidget);
    expect(find.text('Dumbbell bench press'), findsOneWidget);
    expect(find.text('Rest 0:25'), findsOneWidget);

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

  for (final (size, scale) in [
    (const Size(360, 780), 2.0),
    (const Size(320, 568), 1.0),
    (const Size(320, 568), 2.0),
    (const Size(780, 360), 1.0),
    (const Size(780, 360), 2.0),
  ]) {
    for (final dark in [true, false]) {
      testWidgets('nothing overflows and the button is on screen at $size, ${scale}x (dark: $dark)', (tester) async {
        await tester.open(
          textScale: scale,
          dark: dark,
          size: size,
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
        final button = tester.getRect(done());
        expect(button.top, greaterThan(0));
        expect(button.bottom, lessThanOrEqualTo(size.height));
        await tester.hit(done());
        expect(tester.takeException(), isNull);
        expect(tester.getRect(find.text('Skip rest')).bottom, lessThanOrEqualTo(size.height));
        await tester.hit(find.text('Skip rest'));
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('on its side the rest shows what comes next beside the time', (tester) async {
    await tester.open(size: const Size(780, 360));
    await tester.hit(done());
    final next = tester.getRect(find.text('22.5 kg, 10 times'));
    expect(next.left, greaterThan(390));
    expect(next.bottom, lessThan(tester.getRect(find.text('30 seconds more')).top));
    expect(tester.getRect(find.text('1:30')).right, lessThan(390));
    expect(tester.takeException(), isNull);
  });

  testWidgets('with large words only the middle scrolls, and the button stays', (tester) async {
    await tester.open(textScale: 2, size: const Size(320, 568));
    Finder scrolled(String text) => find.descendant(of: find.byType(SingleChildScrollView), matching: find.text(text));
    expect(scrolled('How to do it'), findsOneWidget);
    expect(scrolled('Done'), findsNothing);
    await tester.hit(done());
    expect(scrolled('You did'), findsOneWidget);
    expect(scrolled('Skip rest'), findsNothing);
  });

  testWidgets('a carry with three numbers fits at 200% text', (tester) async {
    await tester.open(
      textScale: 2,
      size: const Size(320, 780),
      routine: () => saveRoutine([
        item('dumbbell-farmer-carry', [planned(grams: 142500, seconds: 5400, metres: 12340)]),
      ]),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getRect(done()).bottom, lessThanOrEqualTo(780));
  });

  testWidgets('targets are at least 48 px and labelled', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.open(size: const Size(320, 780));
    Future<void> check() async {
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    }

    await check();
    await tester.hit(done());
    await check();
    await tester.hit(find.text('Skip rest'));
    await check();
    await tester.hit(marks());
    await check();
    semantics.dispose();
  });

  testWidgets('a taken machine offers only what does without it', (tester) async {
    await tester.open(
      routine: () => saveRoutine([
        item(
          'lat-pulldown',
          [planned(grams: 45000, reps: 10)],
          alternatives: ['wide-grip-lat-pulldown', 'neutral-grip-lat-pulldown', 'machine-seated-cable-row'],
        ),
      ]),
    );
    await tester.hit(find.text('Machine taken?'));
    final sheet = find.byType(BottomSheet);
    Finder offered(Pattern name) => find.descendant(of: sheet, matching: find.textContaining(name));
    expect(offered(RegExp('[Pp]ulldown')), findsNothing);
    expect(offered('Seated row'), findsOneWidget);
    expect(offered('row'), findsNWidgets(2));
    expect(offered('Choose another exercise'), findsOneWidget);
    await tester.hit(offered('Seated row'));
    expect(live.workout!.exercises.single.exercise.id, 'machine-seated-cable-row');
  });

  for (final (scale, size, still) in [
    (1.0, const Size(360, 780), const Size(88, 80)),
    (2.0, const Size(320, 568), const Size(56, 56)),
  ]) {
    testWidgets('the stills to choose from are ${still.width} wide at ${scale}x, in rows of at least 92', (
      tester,
    ) async {
      await tester.open(textScale: scale, size: size);
      await tester.hit(find.text('Machine taken?'));
      await tester.answer();
      final sheet = find.byType(BottomSheet);
      final pictures = find.descendant(of: sheet, matching: find.byType(ExerciseImage));
      expect(pictures, findsWidgets);
      expect(tester.getSize(pictures.first), still);
      expect(
        tester.getSize(find.ancestor(of: pictures.first, matching: find.byType(SheetRow))).height,
        greaterThanOrEqualTo(92),
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('after a set the weight is what it says it changes', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.open(routine: () => upper(rest: 90));
    await tester.hit(done());
    expect(find.bySemanticsLabel('You did 10 times, change the weight'), findsOneWidget);
    semantics.dispose();
  });

  const rower = 'steady-state-rowing-machine';

  testWidgets('the heading is the short name, and "How to" has the full one', (tester) async {
    await tester.open(
      routine: () => saveRoutine([
        item(rower, [planned(seconds: 300)]),
      ]),
    );
    expect(find.text('Rowing machine'), findsOneWidget);
    expect(find.text('Steady-state rowing machine'), findsNothing);
    await tester.hit(find.text('How to do it'));
    expect(find.text('Steady-state rowing machine'), findsOneWidget);
  });

  testWidgets('two with one short name keep their full ones', (tester) async {
    await tester.open(
      routine: () async {
        final own = await store.createExercise(
          new_: const core.NewExercise(name: 'Rowing machine', kind: core.Kind.duration, muscle: 'Core'),
        );
        return saveRoutine([
          item(rower, [planned(seconds: 300)]),
          item(own.id, [planned(seconds: 60)]),
        ]);
      },
    );
    expect(find.text('Steady-state rowing machine'), findsOneWidget);
    expect(find.text('Rowing machine'), findsNothing);
  });

  group('distance in a warm-up or stretch', () {
    Future<void> shown(WidgetTester tester, core.Section section, {int? metres}) => tester.open(
      routine: () => saveRoutine([
        core.RoutineExercise(
          section: section,
          exerciseId: rower,
          notes: '',
          sets: [planned(seconds: 300, metres: metres)],
          alternatives: const [],
        ),
      ]),
    );

    for (final section in [core.Section.warmUp, core.Section.stretch]) {
      testWidgets('is not asked for when neither the plan nor last time had one (${section.name})', (tester) async {
        await shown(tester, section);
        expect(find.text('km'), findsNothing);
        expect(find.text('5:00'), findsOneWidget);
      });
    }

    testWidgets('is there when the plan has one', (tester) async {
      await shown(tester, core.Section.warmUp, metres: 1000);
      expect(find.text('km'), findsOneWidget);
    });

    testWidgets('is there when last time had one', (tester) async {
      await tester.runAsync(() async {
        await live.start(null);
        await live.addExercises([rower]);
        final set = live.workout!.exercises.single.sets.first.id;
        await live.setValues(set, (_) => const core.Values(durationS: 300, distanceM: 900));
        await live.complete(set);
        await live.finish(name: 'Row', notes: '', endedMs: clock, updateRoutine: false);
      });
      await tester.open(
        routine: () => saveRoutine([
          item(rower, [planned(seconds: 300)]),
        ]),
      );
      expect(find.text('km'), findsOneWidget);
    });

    testWidgets('stays as it was in the workout itself', (tester) async {
      await shown(tester, core.Section.workout);
      expect(find.text('km'), findsOneWidget);
    });
  });

  group('the note of last time', () {
    const long = 'Seat on 4, knee pad on 2, and the wide bar from the rack by the window';

    Future<int> noted(String note) async {
      final routine = await upper(rest: 0);
      final workout = await store.startWorkout(routineId: routine, nowMs: 1000);
      await store.setNote(workoutExerciseId: workout.exercises.first.id, note: note);
      await store.completeSet(setId: workout.exercises.first.sets.first.id, nowMs: 1000);
      await store.finishWorkout(name: 'Upper', notes: '', endedMs: 2000, updateRoutine: false);
      return routine;
    }

    testWidgets('is one line on the first set, and whole with the sets', (tester) async {
      await tester.open(routine: () => noted('$long\nSecond line'));
      final line = find.text('Last note: $long Second line');
      expect(tester.widget<Text>(line).maxLines, 1);
      expect(tester.widget<Text>(line).overflow, TextOverflow.ellipsis);
      await tester.hit(marks());
      expect(find.text('Last note: $long\nSecond line'), findsOneWidget);
      await tester.tapAt(const Offset(20, 8));
      await tester.answer();
      await tester.pump(const Duration(seconds: 1));
      await tester.hit(done());
      expect(find.textContaining('Last note'), findsNothing);
    });

    testWidgets('is only with the sets when the words are large', (tester) async {
      await tester.open(routine: () => noted('Seat on 4'), textScale: 2, size: const Size(320, 568));
      expect(find.textContaining('Last note'), findsNothing);
      await tester.hit(marks());
      expect(find.text('Last note: Seat on 4'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('fits on a small phone', (tester) async {
      await tester.open(routine: () => noted(long), size: const Size(320, 568));
      expect(find.textContaining('Last note'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('is written on a sheet and kept', (tester) async {
      await tester.open();
      await tester.hit(marks());
      await tester.hit(find.text('Note'));
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Seat height, grip, how it felt'), findsWidgets);
      await tester.enterText(find.byType(TextField), 'Seat on 4');
      await tester.hit(find.widgetWithText(BigButton, 'Save'));
      expect(live.workout!.exercises.first.notes, 'Seat on 4');
      // Closed without saving, it stays.
      await tester.hit(marks());
      await tester.hit(find.text('Note'));
      await tester.enterText(find.byType(TextField), 'Other');
      await tester.tapAt(const Offset(20, 8));
      await tester.answer();
      expect(live.workout!.exercises.first.notes, 'Seat on 4');
    });

    testWidgets('can be cleared, and then does not come back', (tester) async {
      var routine = 0;
      await tester.open(routine: () async => routine = await noted('Seat on 4'));
      await tester.hit(marks());
      await tester.hit(find.text('Note'));
      expect(find.byType(AlertDialog), findsNothing);
      await tester.hit(find.text('Clear'));
      expect(find.textContaining('Last note'), findsNothing);
      await tester.runAsync(() async {
        await live.discard();
        await live.start(routine);
      });
      await tester.answer();
      expect(live.workout!.exercises.first.lastNote, isNull);
      // With nothing to clear there is no such word.
      await tester.hit(marks());
      await tester.hit(find.text('Note'));
      expect(find.text('Clear'), findsNothing);
    });

    testWidgets('is not there when there is none', (tester) async {
      await tester.open(routine: () => noted(''));
      expect(find.textContaining('Last note'), findsNothing);
      await tester.hit(marks());
      expect(find.textContaining('Last note'), findsNothing);
      expect(find.text('Seat height, grip, how it felt'), findsOneWidget);
    });
  });

  testWidgets('a screen reader reads the set page in the order of the work', (tester) async {
    final semantics = tester.ensureSemantics();
    // Tall enough for all of it: a screen reader skips what has scrolled out of sight.
    await tester.open(routine: () => upper(rest: 0), size: const Size(360, 1100));
    await tester.hit(done());
    expect(tester.readOrder(), [
      'Dumbbell press',
      startsWith('Sit with the dumbbells'),
      'Picture of Dumbbell bench press, play again',
      'Set 2 of 3, see and change the sets',
      '22.5 kilograms, type a number',
      'Less weight',
      'More weight',
      '10 times, type a number',
      'Fewer times',
      'More times',
      'Done, set 2, 22.5 kilograms, 10 times',
      'How to do it',
      'Machine taken?',
      'Undo',
      'Exercise 1 of 2, see all',
      'Back to Today',
    ]);
    semantics.dispose();
  });
}
