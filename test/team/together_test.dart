/// Training together in the workout: the one line, the page "Together", and who it was with.
library;

import 'package:fit_app/progress/source.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/team/beside.dart';
import 'package:fit_app/team/session.dart';
import 'package:fit_app/team/strip.dart';
import 'package:fit_app/team/together_page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/done_page.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/live_page.dart';
import 'package:fit_app/you/past_workout_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../library_support.dart' show LibraryTester;
import '../live_support.dart';
import '../online/fake.dart';
import '../support.dart';
import 'rig.dart';

/// Does a tap once what has just appeared takes taps.
Future<void> tapOn(WidgetTester tester, Finder found) async {
  await tester.pump(Settle.time);
  await tester.ensureVisible(found.first);
  await tester.pump(const Duration(milliseconds: 500));
  await tester.tap(found.first);
  await tester.answer();
}

class _Theirs extends Source {
  const _Theirs();
  @override
  bool get own => false;
}

final _line = find.byType(TeamStrip);
Finder _said(String words) => find.descendant(of: _line, matching: find.text(words));
final _done = find.widgetWithText(BigButton, 'Done');

/// What someone resting after their first of three sets says.
Map<String, Object?> resting({bool hide = false}) => {
  'exercise': 0,
  'set': 1,
  'of': 3,
  'rest_until': clock + 47000,
  'hide_weights': hide,
  'exercises': [
    {
      'slot': 0,
      'sets': [
        {'set': 0, if (!hide) 'weight_g': 32500, 'reps': 10},
      ],
    },
  ],
};

Map<String, Object?> at(int set, {int exercise = 0}) => {'exercise': exercise, 'set': set, 'of': 3};

/// What someone about to do set [set] says, with the ones before it done.
Map<String, Object?> did(int set) => {
  ...at(set),
  'exercises': [
    {
      'slot': 0,
      'sets': [
        for (var i = 0; i < set; i++) {'set': i, 'reps': 8},
      ],
    },
  ],
};

/// The workout page of one who is in a team workout with [others].
Future<Rig> training(WidgetTester tester, List<Map<String, Object?>> Function(Rig rig) others) async {
  final rig = Rig();
  await rig.open(tester);
  await rig.join(tester, withOthers: false);
  rig.welcome(others: others(rig));
  await tester.load(const LivePage());
  return rig;
}

Future<void> toTogether(WidgetTester tester) => tapOn(tester, _line);

void main() {
  useLiveModel();

  testWidgets('the line says the most useful thing, and Done stays where it is', (tester) async {
    final rig = await training(tester, (rig) => []);
    final place = tester.getRect(_done);
    final line = tester.getRect(_line);
    expect(line.height, greaterThanOrEqualTo(52));
    void still(String words) {
      expect(_said(words), findsOneWidget, reason: words);
      expect(tester.getRect(_done), place, reason: words);
      expect(tester.getRect(_line), line, reason: words);
    }

    still('Nobody else yet. They can join at any time.');
    Future<void> hear(Map<String, Object?> message) async {
      rig.socket.line.hear(message);
      await tester.answer();
      // The words change at most once in 3 seconds.
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
    }

    Map<String, Object?> member(Map<String, Object?> m) => {'type': 'member', 'member': m};
    await hear(member(rig.member(asha, 'Anu', state: resting())));
    await hear(member(rig.member(ravi, 'Vishnu', state: at(2))));
    await tester.pump(const Duration(seconds: 8));
    await tester.pumpAndSettle();
    still('Anu rests, Vishnu is at set 3');
    await hear(
      member(
        rig.member(
          ravi,
          'Vishnu',
          state: {
            ...at(2),
            'exercises': [
              {
                'slot': 0,
                'sets': [
                  {'set': 0, 'reps': 8},
                  {'set': 1, 'reps': 8},
                ],
              },
            ],
          },
        ),
      ),
    );
    still('Vishnu did set 2');
    await hear({'type': 'cheer', 'from': asha, 'cheer': 'nice'});
    still('Anu: Nice!');
    await tester.pump(const Duration(seconds: 8));
    await tester.pumpAndSettle();
    // The session's own timers run by the real clock here: what they would end by now is ended.
    team!
      ..heard = null
      ..news = null;
    await hear(member(rig.member(meera, 'Grace', state: resting())));
    still('3 others, 2 of them rest');
    await tester.runAsync(() async {
      rig.socket.down = true;
      rig.socket.line.drop();
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    still('Not connected. Your sets are safe on this phone.');
    // And the workout goes on as alone.
    await tapOn(tester, _done);
    expect(live.done, 1);
    await rig.close(tester);
  });

  testWidgets('the line is not on the rest page, which has the way to Together and shows a cheer', (tester) async {
    final rig = await training(tester, (rig) => [rig.member(asha, 'Anu', state: resting())]);
    await tapOn(tester, _done);
    expect(find.text('Skip rest'), findsOneWidget);
    expect(_line, findsNothing);
    rig.socket.line.hear({'type': 'cheer', 'from': asha, 'cheer': 'strong'});
    await tester.answer();
    expect(find.text('Anu: Strong!'), findsOneWidget);
    await tapOn(tester, find.text('Together'));
    expect(find.byType(TogetherPage), findsOneWidget);
    // Resting, the button only goes back.
    await tapOn(tester, find.widgetWithText(BigButton, 'Back'));
    expect(find.byType(TogetherPage), findsNothing);
    expect(live.done, 1);
    await rig.close(tester);
  });

  testWidgets('a second tap on Back does not press what is under it', (tester) async {
    final rig = await training(tester, (rig) => [rig.member(asha, 'Anu', state: resting())]);
    await tapOn(tester, _done);
    final goNow = tester.getCenter(find.text('Skip rest'));
    for (final gap in const [40, 200, 450]) {
      await tapOn(tester, find.text('Together'));
      await tester.pump(Settle.time);
      await tester.tap(find.widgetWithText(BigButton, 'Back'));
      await tester.pump();
      await tester.pump(Duration(milliseconds: gap));
      await tester.tapAt(goNow);
      await tester.answer();
      expect(live.restLeft, isNotNull, reason: '$gap ms');
    }
    // Later it is a tap like any other.
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tapAt(goNow);
    await tester.answer();
    expect(live.restLeft, isNull);
    await rig.close(tester);
  });

  testWidgets('Back that turns into Done under the finger saves nothing', (tester) async {
    final rig = await training(tester, (rig) => [rig.member(asha, 'Anu', state: resting())]);
    await tapOn(tester, _done);
    await tapOn(tester, find.text('Together'));
    await tester.pump(Settle.time);
    final foot = tester.getCenter(find.widgetWithText(BigButton, 'Back'));
    clock += 100000;
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('Done, '), findsOneWidget);
    await tester.tapAt(foot);
    await tester.answer();
    expect(find.byType(TogetherPage), findsOneWidget);
    expect(live.done, 1);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tapAt(foot);
    await tester.answer();
    await tester.pumpAndSettle();
    expect(live.done, 2);
    await rig.close(tester);
  });

  testWidgets('Done on Together saves the set of my page, once, also when tapped twice', (tester) async {
    final rig = await training(tester, (rig) => [rig.member(asha, 'Anu', state: resting())]);
    await toTogether(tester);
    final button = find.widgetWithText(BigButton, 'Done, 22.5 kg, 8 times');
    expect(button, findsOneWidget);
    await tester.pump(Settle.time);
    await tester.tap(button);
    await tester.tap(button, warnIfMissed: false);
    await tester.answer();
    await tester.pumpAndSettle();
    expect(find.byType(TogetherPage), findsNothing);
    expect(live.done, 1);
    // As from my page: the rest runs, its alert is set and Undo takes it back.
    expect(find.text('Skip rest'), findsOneWidget);
    expect(alert.at, isNotNull);
    await tapOn(tester, find.text('Undo'));
    expect(live.done, 0);
    expect(alert.at, isNull);
    await rig.close(tester);
  });

  testWidgets('without a connection, Done on Together saves all the same', (tester) async {
    final rig = await training(tester, (rig) => [rig.member(asha, 'Anu', state: at(1))]);
    await toTogether(tester);
    await tester.runAsync(() async {
      rig.socket.down = true;
      rig.service.offline = true;
      rig.socket.line.drop();
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.answer();
    await tapOn(tester, find.textContaining('Done, '));
    expect(live.done, 1);
    await rig.close(tester);
  });

  testWidgets('Together shows everyone in the order they came, me first', (tester) async {
    final rig = await training(
      tester,
      (rig) => [
        rig.member(asha, 'Anu', state: resting()),
        rig.member(ravi, 'Vishnu', state: resting(hide: true)),
        rig.member(meera, 'Grace', state: at(0, exercise: 1), here: true),
      ],
    );
    await toTogether(tester);
    // All four at once, to compare where they stand.
    tester.view.physicalSize = tester.view.physicalSize * 2;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pump();
    final tops = [
      for (final name in ['You', 'Anu', 'Vishnu', 'Grace']) tester.getTopLeft(find.text(name)).dy,
    ];
    expect(tops, orderedEquals([...tops]..sort()));
    expect(find.text('Rests, 0:47 left'), findsNWidgets(2));
    expect(find.text('32.5 kg, 10 times'), findsOneWidget);
    expect(find.text('10 times. Vishnu hides the weights'), findsOneWidget);
    await tester.scrollUntilVisible(find.textContaining('Lat pulldown, set 1 of 3'), 100);
    await tester.scrollUntilVisible(find.text('Hide my weights'), 100);
    expect(find.text('Hide my weights'), findsOneWidget);
    expect(find.textContaining('Set done', findRichText: true), findsOneWidget, reason: 'what the bars mean');
    await tapOn(tester, find.text('Hide my weights'));
    expect(team!.hideWeights, true);
    expect(find.text('Show my weights'), findsOneWidget);
    await rig.close(tester);
  });

  testWidgets('where an exercise comes twice, my place is the one in the routine', (tester) async {
    final rig = Rig();
    await rig.open(tester);
    await rig.join(tester, withOthers: false);
    final shared = Rig.plan['routines']! as List;
    final exercises = (shared.single as Map)['exercises'] as List;
    // The bench again, after the pulldown, and the other one is there as well.
    final twice = {
      ...Rig.plan,
      'routines': [
        {
          'name': 'Push together',
          'exercises': [...exercises, exercises.first],
        },
      ],
    };
    await tester.runAsync(() async {
      await live.addExercises([bench]);
      for (final row in live.workout!.exercises.take(2)) {
        for (final set in row.sets) {
          await live.complete(set.id);
        }
      }
      await live.skipRest();
    });
    rig.welcome(
      routine: twice,
      others: [rig.member(asha, 'Anu', state: at(0, exercise: 2))],
    );
    await tester.answer();
    await tester.load(const TogetherPage());
    expect(find.textContaining('exercises ahead'), findsNothing);
    // Mine and theirs.
    expect(find.text('Set 1 of 3'), findsNWidgets(2));
    await rig.close(tester);
  });

  testWidgets('with a screen reader, Undo of leaving holds until the next tap', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      accessibleNavigation: true,
    );
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final rig = await training(tester, (rig) => [rig.member(asha, 'Anu', state: at(1))]);
    final leave = 'DELETE /v1/teams/$teamId/members/${FakeService.myId}';
    await toTogether(tester);
    await tapOn(tester, find.text('Leave the others'));
    await tester.pump(const Duration(seconds: 60));
    await tester.answer();
    expect(rig.service.requests, isNot(contains(leave)));
    await tapOn(tester, find.text('Undo'));
    expect(team!.attached, true);
    expect(rig.service.requests, isNot(contains(leave)));

    await tester.pumpAndSettle();
    await toTogether(tester);
    await tapOn(tester, find.text('Leave the others'));
    await tester.pump(const Duration(seconds: 60));
    expect(rig.service.requests, isNot(contains(leave)));
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await tester.answer();
    expect(rig.service.requests, contains(leave));
    expect(team!.attached, false);
    await rig.close(tester);
  });

  testWidgets('who has not done a set is not counted as trained with', (tester) async {
    final rig = await training(
      tester,
      (rig) => [rig.member(asha, 'Anu', state: resting()), rig.member(meera, 'Grace', n: 0)],
    );
    final workout = live.workout!.id;
    final kept = await tester.core(() => store.workoutPeople(id: workout));
    expect([for (final p in kept) p.name], ['Anu']);
    await rig.close(tester);
  });

  testWidgets('three words to whoever rests, not to me, and not after twenty', (tester) async {
    final rig = await training(
      tester,
      (rig) => [rig.member(asha, 'Anu', state: resting()), rig.member(ravi, 'Vishnu', state: at(1))],
    );
    await toTogether(tester);
    expect(find.text('Nice!'), findsOneWidget);
    for (var i = 0; i < 20; i++) {
      await tester.tap(find.text('Nice!'));
      await tester.pump();
    }
    expect(rig.socket.line.said.where((m) => m['type'] == 'cheer'), hasLength(20));
    expect(rig.socket.line.said.last, containsPair('to', asha));
    await tester.answer();
    expect(find.text('Nice!'), findsNothing);
    await rig.close(tester);
  });

  testWidgets('leaving the others asks nothing, and can be taken back for six seconds', (tester) async {
    final rig = await training(tester, (rig) => [rig.member(asha, 'Anu', state: at(1))]);
    final leave = 'DELETE /v1/teams/$teamId/members/${FakeService.myId}';
    await toTogether(tester);
    await tapOn(tester, find.text('Leave the others'));
    expect(find.byType(TogetherPage), findsNothing);
    expect(find.text(youLeft), findsOneWidget);
    expect(_said('Anu is at set 2'), findsNothing);
    await tapOn(tester, find.text('Undo'));
    await tester.pump(const Duration(seconds: 7));
    await tester.answer();
    expect(rig.service.requests, isNot(contains(leave)));
    expect(team!.attached, true);

    await tester.pumpAndSettle();
    await toTogether(tester);
    await tapOn(tester, find.text('Leave the others'));
    await tester.pump(const Duration(seconds: 7));
    await tester.answer();
    expect(rig.service.requests, contains(leave));
    expect(team!.attached, false);
    expect(live.workout, isNotNull);
    // Said once, in the note with "Undo", and not again over the workout.
    expect(find.byTooltip('Close'), findsNothing);
    await rig.close(tester);
  });

  testWidgets('after I left, Done says what they had done, not that they still train', (tester) async {
    final rig = await training(tester, (rig) => [rig.member(asha, 'Anu', state: resting())]);
    await tester.runAsync(team!.leave);
    await tester.answer();
    await tapOn(tester, _done);
    final workout = live.workout!.id;
    await tester.runAsync(() => live.finish(name: 'Push', notes: '', endedMs: clock + 1000, updateRoutine: false));
    await tester.answer();
    await tester.load(DonePage(workout, before: const {}));
    await tester.scrollUntilVisible(find.text('Anu'), 100);
    expect(find.descendant(of: find.byType(Companions), matching: find.text('1 set')), findsOneWidget);
    expect(find.textContaining('Still training'), findsNothing);
    await rig.close(tester);
  });

  testWidgets('leaving without a connection says when the others see it', (tester) async {
    final rig = await training(tester, (rig) => [rig.member(asha, 'Anu', state: at(1))]);
    await toTogether(tester);
    await tester.runAsync(() async {
      rig.socket.down = true;
      rig.service.offline = true;
      rig.socket.line.drop();
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tapOn(tester, find.text('Leave the others'));
    await tester.pump(const Duration(seconds: 7));
    await tester.answer();
    expect(find.text('$youLeft $othersLater'), findsOneWidget);
    await rig.close(tester);
  });

  testWidgets('who it was with is kept, said on Done and on the past workout, and goes with it', (tester) async {
    final rig = await training(
      tester,
      (rig) => [
        rig.member(asha, 'Anu Kurian', state: {...resting(), 'finished': true}),
        rig.member(ravi, 'Vishnu Menon', state: did(1)),
        rig.member('e' * 32, 'Ayla', state: resting()),
        rig.member(meera, 'Grace', n: 0),
      ],
    );
    // Gone before doing a set: not someone one trained with.
    rig.socket.line.hear({'type': 'gone', 'id': meera, 'why': 'left'});
    // Gone after one: they were, and are no longer training here.
    rig.socket.line.hear({'type': 'gone', 'id': 'e' * 32, 'why': 'left'});
    await tester.answer();
    await tapOn(tester, _done);
    final workout = live.workout!.id;
    Future<List<String>> names() async => [
      for (final p in await tester.core(() => store.workoutPeople(id: workout))) p.name,
    ];
    expect(await names(), ['Anu Kurian', 'Vishnu Menon', 'Ayla']);
    await tester.runAsync(() => live.finish(name: 'Push', notes: '', endedMs: clock + 1000, updateRoutine: false));
    await tester.answer();
    expect(await names(), ['Anu Kurian', 'Vishnu Menon', 'Ayla']);

    await tester.load(DonePage(workout, before: const {}));
    await tester.scrollUntilVisible(find.text('Vishnu Menon'), 100);
    // Anu has finished and Ayla has left: their sets. Vishnu goes on.
    expect(find.descendant(of: find.byType(Companions), matching: find.text('1 set')), findsNWidgets(2));
    expect(find.text('Still training, set 2 of 3'), findsOneWidget);
    await tester.load(PastWorkoutPage(id: workout));
    expect(find.text('Trained with Anu Kurian, Vishnu Menon and Ayla.'), findsOneWidget);
    // Somebody else's workout of the same number, as a trainer sees a client's, is not said to have been
    // with my people.
    await tester.pumpWidget(const SizedBox());
    await tester.load(PastWorkoutPage(id: workout, source: const _Theirs()));
    expect(find.textContaining('Trained with'), findsNothing);
    await tester.core(() => store.deleteWorkout(id: workout));
    expect(await names(), isEmpty);
    await rig.close(tester);
  });

  testWidgets('a restart in the middle keeps those who had left', (tester) async {
    final rig = await training(tester, (rig) => [rig.member(asha, 'Anu', state: resting())]);
    final workout = live.workout!.id;
    await tester.pumpWidget(const SizedBox());
    // As a new start of the app: nothing of the others is in memory.
    await tester.runAsync(() async {
      beside!.dispose();
      beside = Beside(team!);
    });
    rig.welcome(others: [rig.member(ravi, 'Vishnu', state: did(1))]);
    await tester.answer();
    final kept = await tester.core(() => store.workoutPeople(id: workout));
    expect([for (final p in kept) p.name], ['Anu', 'Vishnu']);
    await rig.close(tester);
  });

  testWidgets('the line and Together are read as one text each', (tester) async {
    final handle = tester.ensureSemantics();
    final rig = await training(
      tester,
      (rig) => [rig.member(asha, 'Anu', state: resting()), rig.member(ravi, 'Vishnu', state: at(2))],
    );
    expect(
      find.bySemanticsLabel('Training with Anu and Vishnu. Anu rests, Vishnu is at set 3. Opens Together.'),
      findsOneWidget,
    );
    await toTogether(tester);
    expect(find.bySemanticsLabel('Anu, set 2 of 3, rests, 47 seconds left, 32.5 kilograms, 10 times'), findsOneWidget);
    expect(find.bySemanticsLabel('Say Nice to Anu'), findsOneWidget);
    handle.dispose();
    await rig.close(tester);
  });

  testWidgets('on the smallest phone, weight and reps are whole with the line, without the how-to', (tester) async {
    final rig = await training(tester, (rig) => [rig.member(asha, 'Anu', state: resting())]);
    await tester.pumpWidget(const SizedBox());
    await tester.load(const LivePage());
    tester.view.physicalSize = const Size(320, 568);
    await tester.answer();
    // Where the numbers scroll ends, and the words under it begin.
    final end = tester.getRect(find.byType(SingleChildScrollView).first).bottom;
    for (final number in ['22.5', '8']) {
      expect(tester.getRect(find.text(number)).bottom, lessThanOrEqualTo(end), reason: number);
    }
    expect(tester.getRect(_done).bottom, lessThanOrEqualTo(568));
    expect(find.textContaining('dumbbells on your thighs'), findsNothing);
    expect(find.text('How to do it'), findsOneWidget);
    // Where there is room, the first times still say how.
    tester.view.physicalSize = const Size(360, 780);
    await tester.answer();
    expect(find.textContaining('dumbbells on your thighs'), findsOneWidget);
    await rig.close(tester);
  });

  testWidgets('eight people fit 320 px and 200% text', (tester) async {
    final rig = await training(
      tester,
      (rig) => [
        for (var i = 1; i < 8; i++) rig.member('$i' * 32, 'Maximiliane Featherstonehaugh $i', state: resting()),
      ],
    );
    await tester.pumpWidget(const SizedBox());
    await tester.load(const LivePage(), textScale: 2);
    tester.view.physicalSize = const Size(320, 568);
    await tester.answer();
    expect(tester.takeException(), isNull);
    expect(_said('7 others, all rest'), findsOneWidget);
    await toTogether(tester);
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(find.text('Leave the others'), 300, maxScrolls: 100);
    expect(tester.takeException(), isNull);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await rig.close(tester);
  });
}
