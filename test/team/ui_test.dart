import 'dart:async';
import 'dart:convert';

import 'package:fit_app/online/online.dart';
import 'package:fit_app/team/invite_page.dart';
import 'package:fit_app/team/session.dart';
import 'package:fit_app/team/strip.dart';
import 'package:fit_app/team/team_page.dart';
import 'package:fit_app/team/words.dart';
import 'package:fit_app/online/profile_page.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/week/today_page.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/live_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../library_support.dart' show LibraryTester;
import '../live_support.dart';
import '../online/fake.dart';
import '../support.dart';
import 'rig.dart';

extension on WidgetTester {
  /// A person in the strip, by name.
  Future<void> person(String name) => tapOn(find.text(name));

  /// Does the set in hand.
  Future<void> tickFirst() => tapOn(find.widgetWithText(BigButton, 'Done'));

  Future<void> finishNow() async {
    await tapOn(find.bySemanticsLabel(RegExp(r', see all$')));
    await tapOn(find.text('Finish now'));
  }

  Future<void> tapOn(Finder found) async {
    // What has just appeared ignores taps for a moment.
    await pump(Settle.time);
    await ensureVisible(found.first);
    // A sheet still scrolling would take the tap as a stop.
    await pump(const Duration(milliseconds: 500));
    await tap(found.first);
    await answer();
  }
}

void main() {
  useLiveModel();

  testWidgets('a build without the online part shows nothing of it', (tester) async {
    expect([online, team], [null, null]);
    await tester.load(const Material(child: TodayPage()));
    expect(find.text('Train together'), findsNothing);
    await tester.load(const Material(child: Column(children: [TeamEntry()])));
    expect(find.text('Train together'), findsNothing);
    await tester.load(Material(child: Column(children: [TeamStrip()])));
    expect(tester.getSize(find.byType(TeamStrip)).height, 0);
  });

  testWidgets('the way in on Today is written like the other second choices', (tester) async {
    final rig = Rig();
    await rig.open(tester);
    await tester.core(upper);
    await tester.load(const Material(child: TodayPage()));
    expect(find.widgetWithText(QuietAction, 'Train together'), findsOneWidget);
    await rig.close(tester);
  });

  testWidgets('starting goes to the workout with the code on top, and the workout stays the main thing', (
    tester,
  ) async {
    final rig = Rig();
    await rig.open(tester);
    final routine = await tester.core(upper);
    await tester.load(TeamPage(routine: (name: 'Upper', save: () async => routine)));
    await tester.tapOn(find.text('Start Upper together'));
    expect(find.text('K7MQ 2XPA'), findsOneWidget);
    expect(rig.service.requests, contains('POST /v1/teams'));
    await tester.tapOn(find.byTooltip('Back'));
    expect(find.byType(LivePage), findsOneWidget);
    expect(find.text('Connecting…'), findsOneWidget);
    rig.welcome(others: rig.others);
    await tester.answer();
    // Three others: letters and one short state each.
    expect(find.text('0:47'), findsOneWidget);
    expect(find.descendant(of: find.byType(TeamStrip), matching: find.text('Done')), findsOneWidget);
    expect(find.text('Joined'), findsOneWidget);
    // Ticking a set is as ever.
    await tester.tickFirst();
    expect(live.done, 1);
    await rig.close(tester);
  });

  testWidgets('without a name it asks for one before a workout is started', (tester) async {
    final rig = Rig(name: '');
    await rig.open(tester);
    final routine = await tester.core(upper);
    await tester.load(TeamPage(routine: (name: 'Upper', save: () async => routine)));
    await tester.tapOn(find.text('Start Upper together'));
    expect(find.text('Add your name first, so others know who they are training with.'), findsOneWidget);
    expect(live.workout, null);
    expect(rig.service.requests, isNot(contains('POST /v1/teams')));
    await rig.close(tester);
  });

  testWidgets('under 18 there is one sentence and nothing to start or join', (tester) async {
    final rig = Rig(adult: false);
    await rig.open(tester, adult: false);
    await tester.load(const TeamPage(code: 'K7MQ2XPA'));
    expect(find.textContaining('18 and over'), findsOneWidget);
    expect(find.text('Join'), findsNothing);
    expect(rig.service.requests, isEmpty);
    await rig.close(tester);
  });

  testWidgets('a link shows who asks and what is trained, and joining starts that workout', (tester) async {
    final rig = Rig()..hosting = false;
    await rig.open(tester);
    await tester.load(const TeamPage(code: 'K7MQ2XPA'));
    expect(find.text('Asha Menon invites you to train.'), findsOneWidget);
    expect(find.text('Dumbbell bench press'), findsOneWidget);
    expect(find.text('3 sets of 8 reps'), findsOneWidget);
    expect(find.text('1 set of 12 reps'), findsOneWidget);
    // Settled here too, as a link comes straight to this page.
    expect(find.text('Hide my weights'), findsOneWidget);
    expect(live.workout, null);
    expect(rig.service.requests, isNot(contains('POST /v1/teams/join')));
    await tester.tapOn(find.text('Join').last);
    expect(find.byType(LivePage), findsOneWidget);
    expect(live.workout!.name, 'Push together');
    await rig.close(tester);
  });

  testWidgets('a routine this version cannot read does not leave one stuck in the session', (tester) async {
    final rig = Rig()..hosting = false;
    final routine = (Rig.plan['routines']! as List).single as Map<String, Object?>;
    rig.service.answers['POST /v1/teams/look'] = {
      'id': teamId,
      'host': 'Asha Menon',
      'plan': {
        ...Rig.plan,
        'format': 99,
        'routines': [routine],
      },
    };
    await rig.open(tester);
    await tester.load(const TeamPage(code: 'K7MQ2XPA'));
    await tester.tapOn(find.text('Join').last);
    expect(rig.service.requests, isNot(contains('POST /v1/teams/join')));
    expect(live.workout, null);
    await rig.close(tester);
  });

  testWidgets('a running workout is brought along and nothing is thrown away', (tester) async {
    final rig = Rig()..hosting = false;
    await rig.open(tester);
    await tester.runAsync(() async {
      await live.start(null);
      await live.addExercises(['barbell-squat']);
    });
    final workout = live.workout!.id;
    await tester.load(const TeamPage(code: 'K7MQ2XPA'));
    expect(find.textContaining('comes with you. Nothing is lost.'), findsOneWidget);
    await tester.tapOn(find.text('Join').last);
    expect(live.workout!.id, workout);
    expect(live.workout!.exercises.single.exercise.id, 'barbell-squat');
    expect(team!.attached, true);
    await rig.close(tester);
  });

  testWidgets('in another team workout already, it asks before leaving that one', (tester) async {
    final rig = Rig()..hosting = false;
    var tries = 0;
    rig.service.answers['POST /v1/teams/join'] = (Asked _) =>
        tries++ == 0 ? FakeService.error(409, 'too_many') : rig.info();
    await rig.open(tester);
    await tester.load(const TeamPage(code: 'K7MQ2XPA'));
    await tester.tapOn(find.text('Join').last);
    expect(find.text('Leave your other team workout?'), findsOneWidget);
    expect(rig.service.requests, isNot(contains('DELETE /v1/teams/$teamId/members/${FakeService.myId}')));
    await tester.tapOn(find.text('Stay in it'));
    expect(rig.service.requests, isNot(contains('DELETE /v1/teams/$teamId/members/${FakeService.myId}')));
    expect(team!.attached, false);
    tries = 0;
    await tester.tapOn(find.text('Join').last);
    await tester.tapOn(find.text('Leave it'));
    expect(rig.service.requests, contains('DELETE /v1/teams/$teamId/members/${FakeService.myId}'));
    expect(team!.attached, true);
    await rig.close(tester);
  });

  testWidgets('a late list of invitations does not replace the next account’s', (tester) async {
    final rig = Rig()..hosting = false;
    final late = Completer<Object?>();
    Map<String, Object?> from(String name) => {
      'items': [
        {
          'team': teamId,
          'from': {'id': asha, 'handle': null, 'name': name},
          'ends_at': clock,
        },
      ],
      'next': null,
    };
    rig.service.answers.addAll({
      'GET /v1/me/invites': late.future,
      'DELETE /v1/sessions/current': null,
      'POST /v1/sessions': {'token': 'token-b', 'expires_at': 0, 'account_id': meera},
    });
    await rig.open(tester);
    await tester.load(const TeamPage());
    rig.service.answers['GET /v1/me/invites'] = from('For the second');
    await tester.runAsync(() async {
      await online!.signOut();
      await online!.signIn('google-b');
    });
    await tester.answer();
    expect(find.text('For the second invites you to train.'), findsOneWidget);
    await tester.runAsync(() async {
      late.complete(from('For the first'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.answer();
    expect(find.text('For the second invites you to train.'), findsOneWidget);
    await rig.close(tester);
  });

  testWidgets('a question asked of one account is not answered for the next', (tester) async {
    final rig = Rig()..hosting = false;
    rig.service.answers.addAll({
      'POST /v1/teams/join': FakeService.error(409, 'too_many'),
      'DELETE /v1/sessions/current': null,
      'POST /v1/sessions': {'token': 'token-b', 'expires_at': 0, 'account_id': meera},
    });
    await rig.open(tester);
    await tester.load(const TeamPage(code: 'K7MQ2XPA'));
    await tester.tapOn(find.text('Join').last);
    await tester.runAsync(() async {
      await online!.signOut();
      await online!.signIn('google-b');
    });
    final asked = rig.service.requests.length;
    await tester.tapOn(find.text('Leave it'));
    expect(rig.service.requests.skip(asked).where((r) => r.contains('/team')), isEmpty);
    await rig.close(tester);
  });

  testWidgets('a person shows their sets and can be cheered; the sheet hides weights and leaves', (tester) async {
    final rig = Rig();
    await rig.open(tester);
    await rig.join(tester);
    await tester.load(const LivePage());
    await tester.tapOn(find.byKey(const ValueKey(ravi)));
    expect(find.text('Barbell squat'), findsOneWidget);
    expect(find.text('10 reps'), findsOneWidget);
    await tester.tapOn(find.text('Nice!'));
    expect(rig.socket.line.said.last, containsPair('to', ravi));
    await tester.tapOn(find.byTooltip('Team workout'));
    await tester.tapOn(find.text('Hide my weights'));
    expect(team!.hideWeights, true);
    await tester.tapOn(find.text('Cheers'));
    expect(team!.cheersOn, false);
    await tester.tapOn(find.text('Leave the team workout'));
    expect(find.text(youLeft), findsOneWidget);
    expect(live.workout, isNotNull);
    await tester.tapOn(find.byTooltip('Close'));
    expect(find.text(youLeft), findsNothing);
    await rig.close(tester);
  });

  testWidgets('the host can remove someone and end it, after asking', (tester) async {
    final rig = Rig();
    await rig.open(tester);
    await rig.join(tester);
    await tester.load(const LivePage());
    await tester.person('AM');
    await tester.tapOn(find.text('Remove from the team workout'));
    expect(rig.service.requests, isNot(contains('DELETE /v1/teams/$teamId/members/$asha')));
    await tester.tapOn(find.text('Let them stay'));
    expect(rig.service.requests, isNot(contains('DELETE /v1/teams/$teamId/members/$asha')));
    await tester.tapOn(find.text('Remove from the team workout'));
    await tester.tapOn(find.text('Remove'));
    expect(rig.service.requests, contains('DELETE /v1/teams/$teamId/members/$asha'));
    await tester.tapOn(find.byTooltip('Team workout'));
    await tester.tapOn(find.text('End it for everyone'));
    expect(rig.service.requests, isNot(contains('DELETE /v1/teams/$teamId')));
    await tester.tapOn(find.text('Go on training'));
    expect(rig.service.requests, isNot(contains('DELETE /v1/teams/$teamId')));
    await tester.tapOn(find.text('End it for everyone'));
    await tester.tapOn(find.text('End it'));
    expect(find.text(youEnded), findsOneWidget);
    await rig.close(tester);
  });

  testWidgets('someone who did not start it can neither invite, remove nor end', (tester) async {
    final rig = Rig();
    await rig.open(tester);
    await rig.join(tester, host: false);
    await tester.load(const LivePage());
    await tester.tapOn(find.byTooltip('Team workout'));
    expect(find.text('Invite'), findsNothing);
    expect(find.text('End it for everyone'), findsNothing);
    await tester.tapOn(find.text('Ravi'));
    expect(find.text('Remove from the team workout'), findsNothing);
    await rig.close(tester);
  });

  testWidgets('three and more others fit side by side, none cut in half; a set just done says more', (tester) async {
    final rig = Rig();
    await rig.open(tester);
    await rig.join(tester, withOthers: false);
    final ids = [for (var i = 1; i <= 6; i++) '$i' * 32];
    Map<String, Object?> one(int i, {int sets = 0}) => rig.member(
      ids[i],
      'Person $i',
      state: {
        'of': 3,
        'exercises': [
          if (sets > 0)
            {
              'slot': 0,
              'sets': [
                for (var s = 0; s < sets; s++) {'set': s, 'reps': 8},
              ],
            },
        ],
      },
    );

    for (final (count, width, atLeast) in [(3, 360.0, 3), (4, 360.0, 4), (6, 360.0, 3), (3, 320.0, 3), (6, 320.0, 3)]) {
      rig.welcome(others: [for (var i = 0; i < count; i++) one(i)]);
      await tester.load(const LivePage());
      tester.view.physicalSize = Size(width, 780);
      await tester.answer();

      void whole(String when) {
        final strip = tester.getRect(find.byType(TeamStrip));
        final button = tester.getRect(find.byTooltip('Team workout'));
        final seen = [
          for (final id in ids.take(count))
            if (find.byKey(ValueKey(id)).evaluate().isNotEmpty) tester.getRect(find.byKey(ValueKey(id))),
        ];
        expect(seen.length, greaterThanOrEqualTo(atLeast == 4 && when != 'quiet' ? 3 : atLeast), reason: when);
        for (final each in seen) {
          expect(each.left >= strip.left && each.right <= button.left + 0.1, true, reason: '$when $count $width');
        }
        final hidden = count - seen.length;
        expect(find.text('+$hidden'), hidden > 0 ? findsOneWidget : findsNothing, reason: '$when $count $width');
        expect(tester.takeException(), isNull);
      }

      whole('quiet');
      expect(find.text('Set 1'), findsWidgets);
      // The last of them finishes a set.
      rig.socket.line.hear({'type': 'member', 'member': one(count - 1, sets: 1)});
      await tester.answer();
      expect(find.byKey(ValueKey(ids[count - 1])), findsOneWidget);
      // In words, when that leaves three in sight.
      if (width == 360 || count == 3) expect(find.text('Bench press'), findsOneWidget, reason: '$count $width');
      whole('news');
      await tester.pumpWidget(const SizedBox());
    }
    await rig.close(tester);
  });

  test('an equipment word is left out only where the name stays clear', () {
    const routine = ['Barbell bench press', 'Dumbbell shoulder press', 'Machine shoulder press', 'Barbell row'];
    expect(shortName('Barbell bench press', routine), 'Bench press');
    // Two would be called the same.
    expect(shortName('Dumbbell shoulder press', routine), 'Dumbbell shoulder press');
    // One word would say too little.
    expect(shortName('Barbell row', routine), 'Barbell row');
    expect(shortName('Smith machine incline press', routine), 'Incline press');
    expect(shortName('Band chest press', routine), 'Band chest press');
  });

  testWidgets('the done page says who it was with', (tester) async {
    final rig = Rig();
    await rig.open(tester);
    await rig.join(tester);
    await tester.load(const LivePage());
    await tester.tickFirst();
    await tester.finishNow();
    await tester.tapOn(find.widgetWithText(BigButton, 'Finish'));
    expect(find.text('Trained with Asha Menon, Ravi and Meera Krishnan.'), findsOneWidget);
    await rig.close(tester);
  });

  testWidgets('a routine one joined is kept among one’s own only when asked for', (tester) async {
    final rig = Rig()..hosting = false;
    await rig.open(tester);
    await tester.load(const TeamPage(code: 'K7MQ2XPA'));
    await tester.tapOn(find.text('Join').last);
    expect(await tester.core(store.routines), isEmpty);
    await tester.runAsync(() => live.setValues(live.benchSets.first.id, (v) => v.change(grams: 20000)));
    await tester.tickFirst();
    await tester.finishNow();
    await tester.tapOn(find.widgetWithText(BigButton, 'Finish'));
    expect(await tester.core(store.routines), isEmpty);
    await tester.tapOn(find.text('Keep this workout'));
    expect((await tester.core(store.routines)).single.name, 'Push together');
    expect(find.text('Kept. It is under Mine.'), findsOneWidget);
    expect(find.text('Keep this workout'), findsNothing);
    await rig.close(tester);
  });

  testWidgets('a routine not kept is forgotten on leaving the done page', (tester) async {
    final rig = Rig()..hosting = false;
    await rig.open(tester);
    await tester.load(const TeamPage(code: 'K7MQ2XPA'));
    await tester.tapOn(find.text('Join').last);
    await tester.runAsync(() => live.setValues(live.benchSets.first.id, (v) => v.change(grams: 20000)));
    await tester.tickFirst();
    await tester.finishNow();
    await tester.tapOn(find.widgetWithText(BigButton, 'Finish'));
    expect(rig.memo.text, contains('"offer"'));
    await tester.tapOn(find.text('Close'));
    await tester.pumpAndSettle();
    await tester.answer();
    expect(team!.keepOffer, null);
    expect(rig.memo.text, isNot(contains('"offer"')));
    await rig.close(tester);
  });

  testWidgets('a routine that is one’s own already is not offered', (tester) async {
    final rig = Rig()..hosting = false;
    await rig.open(tester);
    await tester.core(() async {
      final plan = await store.readPlan(json: jsonEncode(Rig.plan));
      await store.keepRoutine(routine: plan.routines.single);
    });
    await tester.load(const TeamPage(code: 'K7MQ2XPA'));
    await tester.tapOn(find.text('Join').last);
    expect(team!.keepOffer, null);
    expect(await tester.core(store.routines), hasLength(1));
    await rig.close(tester);
  });

  testWidgets('weights can be hidden before starting or joining', (tester) async {
    final rig = Rig();
    await rig.open(tester);
    await tester.load(const TeamPage());
    expect(find.text('To start one, open a workout under Plans and tap With others.'), findsOneWidget);
    await tester.tapOn(find.text('Hide my weights'));
    expect(team!.hideWeights, true);
    expect(rig.memo.text, contains('"hide_weights":true'));
    await rig.close(tester);
  });

  testWidgets('without a connection the sheet and the done page say when the others see it', (tester) async {
    final rig = Rig();
    await rig.open(tester);
    await rig.join(tester);
    await tester.load(const LivePage());
    await tester.tickFirst();
    await tester.runAsync(() async {
      rig.socket.down = true;
      rig.socket.line.drop();
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.answer();
    await tester.tapOn(find.byTooltip('Team workout'));
    expect(find.text(othersLater), findsNothing);
    await tester.tapOn(find.text('Hide my weights'));
    expect(find.text(othersLater), findsOneWidget);
    Navigator.pop(tester.element(find.text('Hide my weights')));
    await tester.answer();
    await tester.finishNow();
    await tester.tapOn(find.widgetWithText(BigButton, 'Finish'));
    expect(find.text(othersLater), findsOneWidget);
    await rig.close(tester);
  });

  testWidgets('discarding without a connection says when the others see it', (tester) async {
    final rig = Rig();
    await rig.open(tester);
    await rig.join(tester);
    await tester.load(const LivePage());
    await tester.tickFirst();
    await tester.runAsync(() async {
      rig.socket.down = true;
      rig.service.offline = true;
      rig.socket.line.drop();
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.answer();
    await tester.finishNow();
    await tester.tapOn(find.text('Delete it'));
    await tester.tapOn(find.text('Delete'));
    expect(find.text(othersLater), findsOneWidget);
    await rig.close(tester);
  });

  testWidgets('signing out without a connection says when the others see it', (tester) async {
    final rig = Rig();
    await rig.open(tester);
    await rig.join(tester);
    await tester.load(
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const AccountPage())),
            child: const Text('Account page'),
          ),
        ),
      ),
    );
    await tester.tapOn(find.text('Account page'));
    rig.service.offline = true;
    await tester.tapOn(find.text('Sign out'));
    expect(find.text(leftAtSignOut), findsOneWidget);
    await rig.close(tester);
  });

  testWidgets('with large words the switch scrolls with the list, so the list keeps its room', (tester) async {
    final rig = Rig()..hosting = false;
    await rig.open(tester);
    Finder inList() => find.ancestor(of: find.text('Hide my weights'), matching: find.byType(ListView));
    await tester.load(const TeamPage(code: 'K7MQ2XPA'));
    expect(inList(), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.load(const TeamPage(code: 'K7MQ2XPA'), textScale: 2);
    await tester.scrollUntilVisible(find.text('Hide my weights'), 200, scrollable: find.byType(Scrollable).last);
    expect(inList(), findsOneWidget);
    await rig.close(tester);
  });

  testWidgets('every team screen fits 320 px and 200% text, in both themes, with labelled targets', (tester) async {
    final rig = Rig();
    rig.service.answers['GET /v1/me/invites'] = {
      'items': [
        {
          'team': teamId,
          'from': {'id': asha, 'handle': 'asha', 'name': 'Asha Menon'},
          'ends_at': clock,
        },
      ],
      'next': null,
    };
    await rig.open(tester);
    final semantics = tester.ensureSemantics();

    Future<void> check(String name) async {
      await tester.answer();
      expect(tester.takeException(), isNull, reason: name);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline), reason: name);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline), reason: name);
    }

    Future<void> show(String name, Widget page, {required bool dark, double scale = 2}) async {
      await tester.load(page, textScale: scale, dark: dark);
      tester.view.physicalSize = const Size(320, 640);
      await check(name);
    }

    for (final dark in [true, false]) {
      await show('door', TeamPage(routine: (name: 'Upper', save: () async => 1)), dark: dark);
      await show('join', const TeamPage(code: 'K7MQ2XPA'), dark: dark);
      await tester.pumpWidget(const SizedBox());
    }
    await rig.join(tester);
    for (final dark in [true, false]) {
      for (final scale in [1.0, 2.0]) {
        await show('live', const LivePage(), dark: dark, scale: scale);
        await tester.tapOn(find.byTooltip('Team workout'));
        await check('sheet');
        await tester.tapOn(find.text('Ravi'));
        await check('person');
        await tester.pumpWidget(const SizedBox());
        await show('invite', const InvitePage(), dark: dark, scale: scale);
        await tester.pumpWidget(const SizedBox());
      }
    }
    semantics.dispose();
    await rig.close(tester);
  });
}
