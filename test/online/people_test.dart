// People, adding someone, the account pages and the rules.
import 'dart:async';

import 'package:fit_app/coach/coach.dart';
import 'package:fit_app/meet/friends_week_page.dart';
import 'package:fit_app/online/actions.dart';
import 'package:fit_app/online/add_page.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/edit_profile_page.dart';
import 'package:fit_app/online/links.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/people_page.dart';
import 'package:fit_app/online/person_page.dart';
import 'package:fit_app/online/profile_page.dart';
import 'package:fit_app/online/publish_page.dart';
import 'package:fit_app/online/qr.dart';
import 'package:fit_app/online/see_page.dart';
import 'package:fit_app/online/shown.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' show Plan, Place;
import 'package:fit_app/team/join_page.dart';
import 'package:fit_app/team/session.dart';
import 'package:fit_app/ui/face.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/you/settings_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../progress_data.dart';
import '../live_support.dart' show item, planned, saveRoutine, useLiveModel;
import '../support.dart';
import '../you_data.dart' show YouTester;
import 'fake.dart';

const _anu = 'b0000000000000000000000000000001';
const _dev = 'b0000000000000000000000000000002';
const _tom = 'b0000000000000000000000000000003';

const friendCode = '1999999999.0123456789abcdef0123456789abcdef';

void main() {
  useLiveModel();
  // A Wednesday.
  final now = DateTime(2026, 12, 30, 14, 20);
  tearDown(() {
    online = null;
    team = null;
  });

  Map<String, Object?> week(Map<String, Object?>? today, {String of = '2026-12-28'}) => {
    'of': of,
    'days': [null, null, today, null, null, null, null],
  };
  Map<String, Object?> person(String id, String name, {Object? week, String? handle}) => {
    'id': id,
    'handle': handle ?? name.split(' ').first.toLowerCase(),
    'name': name,
    'week': ?week,
  };
  Map<String, Object?> page(List<Object> items) => {'items': items, 'next': null};
  const workout = <String, Object?>{
    'brawno_plan': 1,
    'title': 'Upper',
    'place': 'gym',
    'days': 1,
    'week': [],
    'routines': [
      {
        'name': 'Upper',
        'exercises': [
          {
            'id': 'dumbbell-bench-press',
            'sets': [
              {'reps': 8},
            ],
          },
        ],
      },
    ],
  };

  FakeService people() => FakeService()
    ..answers.addAll({
      'GET /v1/me': FakeService.me(),
      'GET /v1/me/counts': {'following': 43, 'followers': 128, 'blocked': 1},
      'GET /v1/me/friends': page([
        person(_tom, 'Tom Ortega', week: week(null)),
        person(_anu, 'Anu Kurian', week: week({'name': 'Legs', 'done': 0})),
        person('b4', 'Fatima Sheikh'),
        person('b5', 'Vishnu Menon', week: week({'name': 'Back', 'done': 1})),
        person('b6', 'Zed Last', week: week({'name': 'Back', 'done': 1}, of: '2026-12-21')),
      ]),
      'GET /v1/me/followers': page([person(_dev, 'Dev Shah'), person(_anu, 'Anu Kurian')]),
      'POST /v1/me/friend-code': {'code': friendCode, 'until': 0},
    });

  Future<List<MethodCall>> open(
    WidgetTester tester,
    Widget page, {
    double textScale = 1,
    Size size = const Size(360, 2000),
    bool fails = false,
  }) async {
    final calls = <MethodCall>[];
    const channel = MethodChannel('online');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (fails) throw PlatformException(code: 'phone', message: 'No app on this phone opens links.');
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    await tester.show(page, textScale: textScale);
    tester.view.physicalSize = size;
    await tester.answer();
    await tester.pump(const Duration(seconds: 1));
    return calls;
  }

  Future<void> hit(WidgetTester tester, Finder found) async {
    await tester.ensureVisible(found);
    await tester.pump();
    await tester.tap(found);
    await tester.answer();
    await tester.pump(const Duration(seconds: 1));
  }

  double top(WidgetTester tester, String words) => tester.getTopLeft(find.text(words)).dy;
  Widget peoplePage() => PeoplePage(now: () => now);

  testWidgets('friends: who trains today first, then by name, and nothing where it is not shown', (tester) async {
    online = await signedIn(people());
    await open(tester, peoplePage());
    // Those whose day is shown, training first; then the rest.
    final order = ['Anu Kurian', 'Vishnu Menon', 'Fatima Sheikh', 'Tom Ortega', 'Zed Last'];
    for (var i = 1; i < order.length; i++) {
      expect(top(tester, order[i]), greaterThan(top(tester, order[i - 1])), reason: order[i]);
    }
    // The workout by its name; who rests has no line saying so.
    expect(find.text('Legs today'), findsOneWidget);
    expect(find.text('Back, done'), findsOneWidget);
    expect(find.text('Rests today'), findsNothing);
    expect(find.text('You added 43'), findsOneWidget);
    expect(find.text('Added you 128'), findsOneWidget);
    // Nobody is suggested and nobody is searched for.
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('friends this week: offered from two who show it, and asks nothing', (tester) async {
    final service = people();
    online = await signedIn(service);
    await open(tester, peoplePage());
    final asked = service.requests.length;
    await hit(tester, find.text('Friends this week'));
    expect(service.requests.length, asked);
    // Who trains today first, then by name; one with a workout today, the day's name.
    expect(top(tester, 'Anu Kurian'), lessThan(top(tester, 'Vishnu Menon')));
    expect(find.text('Legs today'), findsOneWidget);
    expect(find.text('Back today, done'), findsOneWidget);
    expect(find.byType(DayBars), findsNWidgets(2));
    // Who shows no week, an old one or one without a workout is not in it, and nothing says so.
    for (final name in ['Fatima Sheikh', 'Zed Last', 'Tom Ortega']) {
      expect(find.text(name), findsNothing);
    }
    expect(find.textContaining('Friends who show their week.'), findsOneWidget);
    expect(find.text('What people see'), findsOneWidget);
  });

  testWidgets('friends this week is not offered where one friend alone shows it', (tester) async {
    final service = people()
      ..answers['GET /v1/me/friends'] = page([
        person(_anu, 'Anu Kurian', week: week({'name': 'Legs', 'done': 0})),
        person('b4', 'Fatima Sheikh'),
      ]);
    online = await signedIn(service);
    await open(tester, peoplePage());
    expect(find.text('Anu Kurian'), findsOneWidget);
    expect(find.text('Friends this week'), findsNothing);
  });

  testWidgets('friends this week: at most 20', (tester) async {
    online = await signedIn(people());
    final friends = [
      for (var i = 0; i < 30; i++)
        Person.fromJson(person('p$i', 'P${'$i'.padLeft(2, '0')}', week: week({'name': 'Legs', 'done': 0}))),
    ];
    await open(tester, FriendsWeekPage(friends, now: () => now), size: const Size(360, 9000));
    expect(find.byType(DayBars), findsNWidgets(20));
    expect(find.text('P19'), findsOneWidget);
    expect(find.text('P20'), findsNothing);
  });

  testWidgets('a new follower waits for an answer with Follow, and a friend is not', (tester) async {
    final service = people()..answers['PUT /v1/follows/$_dev'] = null;
    online = await signedIn(service);
    await open(tester, peoplePage());
    expect(find.text('Dev Shah wants to be friends'), findsOneWidget);
    expect(find.text('Anu Kurian wants to be friends'), findsNothing);
    await hit(tester, find.text('Accept'));
    expect(service.requests, contains('PUT /v1/follows/$_dev'));
    // A week on, a follower is not new any more.
    await tester.pumpWidget(const SizedBox());
    await open(tester, PeoplePage(now: () => now.add(const Duration(days: 8))));
    expect(find.textContaining('wants to be friends'), findsNothing);
  });

  testWidgets('nobody yet: my code is on the page, the band sends my link, and Add leads to typing theirs', (
    tester,
  ) async {
    final service = people()
      ..answers['GET /v1/me/counts'] = {'following': 0, 'followers': 0, 'blocked': 0}
      ..answers['GET /v1/me/friends'] = page([])
      ..answers['GET /v1/me/followers'] = page([]);
    online = await signedIn(service);
    await refreshAccount(online!, DateTime.now());
    final calls = await open(tester, peoplePage());
    expect(find.text('Train with a friend.'), findsOneWidget);
    expect(find.byType(QrBox), findsOneWidget);
    expect(find.text('Let a friend scan this. You’re friends right away.'), findsOneWidget);
    expect(find.text('You added'), findsNothing);
    await hit(tester, find.text('Send my link'));
    expect(calls.where((c) => c.method == 'shareText'), hasLength(1));
    await hit(tester, find.text('Add'));
    expect(find.byType(AddPage), findsOneWidget);
  });

  testWidgets('nobody yet and under 18: no code, and the reason', (tester) async {
    final service = people()
      ..answers['GET /v1/me'] = FakeService.me(adult: false)
      ..answers['GET /v1/me/counts'] = {'following': 0, 'followers': 0, 'blocked': 0}
      ..answers['GET /v1/me/friends'] = page([])
      ..answers['GET /v1/me/followers'] = page([]);
    online = await signedIn(service, adult: false);
    await open(tester, peoplePage());
    expect(find.byType(QrBox), findsNothing);
    expect(find.text('Follow people to use their plans. Training together is for 18 and over.'), findsOneWidget);
  });

  testWidgets('without internet: the last list, its time, and what waits in one sentence', (tester) async {
    final service = people();
    online = await signedIn(service);
    await open(tester, peoplePage());
    await tester.pumpWidget(const SizedBox());
    service.offline = true;
    await tester.runAsync(() => online!.change('Accept Dev Shah', 'PUT', '/v1/follows/$_dev'));
    await open(tester, PeoplePage(now: () => now.add(const Duration(minutes: 9))));
    expect(find.text('You are not connected to the internet. This is from 14:20.'), findsOneWidget);
    expect(find.text('“Accept Dev Shah” is waiting. It will be sent when you are connected.'), findsOneWidget);
    expect(find.text('Vishnu Menon'), findsOneWidget);
    // Asked for already, so it no longer asks.
    expect(find.textContaining('wants to be friends'), findsNothing);
    online!.dispose();
  });

  testWidgets('the three questions are asked at once', (tester) async {
    final slow = Completer<Object?>();
    final service = people();
    final friends = service.answers['GET /v1/me/friends'];
    service.answers['GET /v1/me/friends'] = slow.future;
    online = await signedIn(service);
    service.asked.clear();
    await tester.show(peoplePage());
    expect(
      service.requests,
      containsAll(['GET /v1/me/counts', 'GET /v1/me/friends', 'GET /v1/me/followers']),
      reason: 'none waits for another',
    );
    slow.complete(friends);
    await tester.answer();
    expect(find.text('Vishnu Menon'), findsOneWidget);
  });

  for (final lost in ['counts', 'followers']) {
    testWidgets('when $lost does not answer, the friends are still there', (tester) async {
      final service = people()..answers['GET /v1/me/$lost'] = FakeService.error(500, 'internal');
      online = await signedIn(service);
      await open(tester, peoplePage());
      expect(find.text('Vishnu Menon'), findsOneWidget);
      expect(find.text('That did not load'), findsNothing);
      expect(find.text('You added 43'), lost == 'counts' ? findsNothing : findsOneWidget);
      expect(find.textContaining('wants to be friends'), lost == 'followers' ? findsNothing : findsOneWidget);
    });
  }

  testWidgets('an older service: the rows without numbers, and nothing lost', (tester) async {
    final service = people()
      ..answers.remove('GET /v1/me/counts')
      ..answers['GET /v1/me/following'] = page([person(_anu, 'Anu Kurian')]);
    online = await signedIn(service);
    await open(tester, peoplePage());
    expect(find.text('Vishnu Menon'), findsOneWidget);
    expect(find.text('You added'), findsOneWidget);
    expect(find.text('43'), findsNothing);
  });

  testWidgets('many followers are said as more than 1000', (tester) async {
    final service = people()..answers['GET /v1/me/counts'] = {'following': 1, 'followers': 1001, 'blocked': 0};
    online = await signedIn(service);
    await open(tester, peoplePage());
    expect(find.text('Added you 1000+'), findsOneWidget);
  });

  testWidgets('a follower without a handle can be removed from the list', (tester) async {
    final service = people()
      ..answers['GET /v1/me/followers'] = page([
        {'id': _dev, 'handle': null, 'name': ''},
      ])
      ..answers['DELETE /v1/followers/$_dev'] = null;
    online = await signedIn(service);
    await open(tester, const PeopleList(PeopleKind.followers));
    await hit(tester, find.text('Remove'));
    expect(service.requests, contains('DELETE /v1/followers/$_dev'));
    expect(find.text('Someone'), findsNothing);
  });

  test('what was typed is read as a handle, a code, or either', () {
    expect(readTyped(' @Anu_K '), (handle: 'anu_k', team: null, meet: null, trainer: null));
    expect(readTyped('https://brawno.pages.dev/u/anu_k'), (handle: 'anu_k', team: null, meet: null, trainer: null));
    expect(readTyped('brawno://join/ABCD2345'), (handle: null, team: 'ABCD2345', meet: null, trainer: null));
    expect(readTyped('abcd 2345'), (handle: null, team: 'ABCD2345', meet: null, trainer: null));
    expect(readTyped('ABCD234567'), (handle: 'abcd234567', team: null, meet: null, trainer: 'ABCD234567'));
    expect(readTyped('k7mq 2xpab'), (handle: null, team: null, meet: 'K7MQ2XPAB', trainer: null));
    // O, 0, I and 1 are in no code.
    expect(readTyped('anukurio'), (handle: 'anukurio', team: null, meet: null, trainer: null));
    expect(readTyped('!!'), (handle: null, team: null, meet: null, trainer: null));
  });

  testWidgets('my code first, black on white, and my link to send', (tester) async {
    // A service from before friend codes: the plain link, by which they ask.
    online = await signedIn(people()..answers.remove('POST /v1/me/friend-code'));
    final calls = await open(tester, const AddPage());
    expect(tester.widget<QrBox>(find.byType(QrBox)).data, 'https://brawno.pages.dev/u/me_myself');
    expect(tester.getSize(find.byType(QrBox)), const Size(312, 312));
    expect(find.text('@me_myself'), findsOneWidget);
    // With nothing typed the one button gives one's own link.
    expect(find.text('Find'), findsNothing);
    await hit(tester, find.text('Send my link'));
    expect(calls.single.arguments, {'text': 'https://brawno.pages.dev/u/me_myself'});
  });

  testWidgets('my code holds a friend code where the service gives one, and a new one before it runs out', (
    tester,
  ) async {
    var made = 0;
    final service = people()
      ..answers['POST /v1/me/friend-code'] = (Asked _) => {'code': '${++made}$friendCode', 'until': 0};
    online = await signedIn(service);
    final calls = await open(tester, const AddPage());
    expect(tester.widget<QrBox>(find.byType(QrBox)).data, 'https://brawno.pages.dev/u/me_myself#1$friendCode');
    expect(find.textContaining('accept'), findsNothing);
    // What is sent on is the plain link: passed around, it must not make friends.
    await hit(tester, find.text('Send my link'));
    expect(calls.single.arguments, {'text': 'https://brawno.pages.dev/u/me_myself'});
    await tester.pump(const Duration(minutes: 5));
    await tester.answer();
    expect(tester.widget<QrBox>(find.byType(QrBox)).data, 'https://brawno.pages.dev/u/me_myself#2$friendCode');
    // Gone with the page.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 11));
    expect(made, 2);
  });

  testWidgets('my code without the service is the plain one, and says that they then have to be accepted', (
    tester,
  ) async {
    final service = people();
    online = await signedIn(service);
    // Who I am was heard the last time the app was connected.
    await tester.runAsync(() => refreshAccount(online!, now));
    service.offline = true;
    await open(tester, const AddPage());
    expect(tester.widget<QrBox>(find.byType(QrBox)).data, 'https://brawno.pages.dev/u/me_myself');
    expect(find.text('With this code they ask, and you accept.'), findsOneWidget);
    // Back again, the next try brings the real one.
    service
      ..offline = false
      ..answers['POST /v1/me/friend-code'] = {'code': friendCode, 'until': 0};
    await tester.pump(const Duration(minutes: 5));
    await tester.answer();
    expect(tester.widget<QrBox>(find.byType(QrBox)).data, endsWith('#$friendCode'));
    expect(find.textContaining('you accept'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('under 18 there is no code of one’s own, only the field', (tester) async {
    online = await signedIn(people()..answers['GET /v1/me'] = FakeService.me(adult: false), adult: false);
    await open(tester, const AddPage());
    expect(find.byType(QrBox), findsNothing);
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('Find opens the person, or says that nothing was found', (tester) async {
    final service = people()
      ..answers['GET /v1/profiles/anuk'] = {
        ...person(_anu, 'Anu Kurian', handle: 'anuk'),
        'line': '',
        'town': '',
        'links': <Object>[],
        'follows': false,
        'follows_me': false,
      }
      ..answers['GET /v1/profiles/anuk/plans'] = page([]);
    online = await signedIn(service);
    await open(tester, const AddPage(), size: const Size(360, 800));
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    await tester.enterText(find.byType(TextField), 'nobody_here');
    await tester.pump();
    await hit(tester, find.text('Find'));
    expect(find.textContaining('Nothing found. Check what you typed.', findRichText: true), findsOneWidget);
    await tester.enterText(find.byType(TextField), '@anuk');
    await tester.pump();
    await hit(tester, find.text('Find'));
    expect(find.byType(PersonPage), findsOneWidget);
  });

  testWidgets('a code of a workout is looked up first, and opens what one would join', (tester) async {
    final service = people()..answers['POST /v1/teams/look'] = {'id': 't' * 32, 'host': 'Asha', 'plan': workout};
    online = await signedIn(service);
    team = TeamSession(online!);
    await open(tester, const AddPage(), size: const Size(360, 800));
    await tester.enterText(find.byType(TextField), 'abcd2345');
    // Away with the cursor's handle, which hangs under the field over the button.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(seconds: 1));
    await hit(tester, find.text('Find'));
    expect(find.byType(JoinPage), findsOneWidget);
    expect(service.requests.where((r) => r == 'POST /v1/teams/look'), hasLength(1));
  });

  testWidgets('a mistyped handle that could be a code finds nothing, and stays here', (tester) async {
    online = await signedIn(people());
    team = TeamSession(online!);
    await open(tester, const AddPage(), size: const Size(360, 800));
    await tester.enterText(find.byType(TextField), 'ankumars');
    // Away with the cursor's handle, which hangs under the field over the button.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(seconds: 1));
    await hit(tester, find.text('Find'));
    expect(find.byType(JoinPage), findsNothing);
    expect(find.textContaining('Nothing found. Check what you typed.', findRichText: true), findsOneWidget);
  });

  testWidgets('after choosing a handle the code is there', (tester) async {
    final service = people()..answers['GET /v1/me'] = FakeService.me(handle: null);
    online = await signedIn(service);
    await open(tester, const AddPage(), size: const Size(360, 800));
    await hit(tester, find.text('Choose a username'));
    service.answers['GET /v1/me'] = FakeService.me();
    Navigator.of(tester.element(find.byType(ProfilePage))).pop();
    await tester.answer();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(QrBox), findsOneWidget);
  });

  Future<void> follow(WidgetTester tester, String link) async {
    const channel = MethodChannel('online');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => call.method == 'takeLink' ? link : null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const SizedBox());
    await tester.show(
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(onPressed: () => openSharedPlan(context), child: const Text('go')),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.answer();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('a link typed by hand still opens, and one that cannot says so', (tester) async {
    online = await signedIn(people());
    for (final (link, handle) in [('u/Anu_K', 'anu_k'), ('u/anuk?x=1', 'anuk')]) {
      await follow(tester, link);
      expect(tester.widget<PersonPage>(find.byType(PersonPage)).handle, handle, reason: link);
    }
    await follow(tester, 'u/');
    expect(find.byType(PersonPage), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    await follow(tester, 'u/a!');
    expect(find.text('This link cannot be opened.'), findsOneWidget);
    expect(readTyped('https://brawno.pages.dev/u/Anu_K?x=1').handle, 'anu_k');
  });

  testWidgets('Friends has no way back as a tab, and one over another page', (tester) async {
    online = await signedIn(people());
    await open(tester, peoplePage());
    expect(find.byTooltip('Back'), findsNothing);
    expect(find.text('Add'), findsOneWidget);
    await open(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => peoplePage())),
          child: const Text('go'),
        ),
      ),
    );
    await hit(tester, find.text('go'));
    expect(find.byTooltip('Back'), findsOneWidget);
  });

  testWidgets('those whose day is shown stand under Today, and the trainer at the foot', (tester) async {
    online = await signedIn(people());
    coaching = Coaching(online!);
    addTearDown(() => coaching = null);
    await open(tester, peoplePage());
    expect(top(tester, 'Today'), lessThan(top(tester, 'Anu Kurian')));
    expect(top(tester, 'Your friends'), greaterThan(top(tester, 'Vishnu Menon')));
    expect(top(tester, 'Your friends'), lessThan(top(tester, 'Fatima Sheikh')));
    expect(top(tester, 'I have a trainer’s code'), greaterThan(top(tester, 'Added you 128')));
  });

  testWidgets('with no profile yet, Friends asks only the name, and then shows my code', (tester) async {
    final service = people()
      ..answers['GET /v1/me'] = FakeService.me(name: '', handle: null)
      ..answers['PUT /v1/me/profile'] = ((Asked _) => FakeService.me(name: 'Meera'))
      ..answers['GET /v1/me/shown'] = {
        'n': 0,
        'year': {'for': 'nobody'},
        'lift': {'for': 'nobody'},
        'week': {'for': 'nobody'},
        'may_name': false,
      };
    online = await signedIn(service);
    await tester.runAsync(() => refreshAccount(online!, now));
    await open(tester, peoplePage());
    expect(find.text('Train with a friend.'), findsOneWidget);
    expect(find.text('Add'), findsNothing);

    await hit(tester, find.text('Make my profile'));
    expect(find.byType(TextField), findsOneWidget, reason: 'the name and nothing else');
    await tester.enterText(find.byType(TextField), 'Meera Pillai');
    service.answers['GET /v1/me'] = FakeService.me(name: 'Meera Pillai', handle: 'meera_pillai');
    service.answers['GET /v1/me/friends'] = page([]);
    service.answers['GET /v1/me/followers'] = page([]);
    service.answers['GET /v1/me/counts'] = {'following': 0, 'followers': 0, 'blocked': 0};
    await hit(tester, find.text('Save'));
    final sent = service.asked.lastWhere((a) => a.method == 'PUT' && a.path == '/v1/me/profile').body! as Map;
    expect(sent['handle'], 'meera_pillai', reason: 'the username is made from the name');
    expect(sent, isNot(contains('avatar')));
    // Straight to my code: no face to draw and nothing to choose first.
    expect(find.text('Use this'), findsNothing);
    expect(find.text('Who may see your training?'), findsNothing);
    expect(find.text('Make my profile'), findsNothing);
    expect(find.text('@meera_pillai'), findsOneWidget);
    // Nothing of the training was chosen to be shown, so nothing was sent about it.
    expect(service.asked.where((a) => a.method == 'PUT' && a.path == '/v1/me/shown'), isEmpty);
  });

  testWidgets('of all that waits on Friends, only the first has the black button, and none an orange one', (
    tester,
  ) async {
    final service = people()
      ..answers['GET /v1/me/friends'] = page([])
      ..answers['GET /v1/me/followers'] = page([person(_dev, 'Dev Shah'), person(_tom, 'Tom Jose')]);
    online = await signedIn(service);
    await open(tester, peoplePage());
    final buttons = tester.widgetList<BigButton>(find.byType(BigButton));
    expect(find.text('Accept'), findsNWidgets(2));
    expect(buttons.where((b) => b.kind.name == 'ink'), hasLength(1));
    expect(buttons.where((b) => b.kind == BigKind.main), isEmpty);
  });

  testWidgets('under 18 Friends offers no profile and no trainer', (tester) async {
    online = await signedIn(people()..answers['GET /v1/me'] = FakeService.me(name: '', adult: false), adult: false);
    coaching = Coaching(online!);
    addTearDown(() => coaching = null);
    await tester.runAsync(() => refreshAccount(online!, now));
    await open(tester, peoplePage());
    expect(find.text('Make my profile'), findsNothing);
    expect(find.text('I have a trainer’s code'), findsNothing);
    expect(find.text('Plan a workout together'), findsNothing);
  });

  testWidgets('removing a follower does not wait behind a follow that fails', (tester) async {
    final service = people()
      ..answers['PUT /v1/follows/$_dev'] = FakeService.error(500, 'internal')
      ..answers['DELETE /v1/followers/$_anu'] = null
      ..offline = true;
    online = await signedIn(service);
    await tester.runAsync(() => online!.change('Accept Dev Shah', 'PUT', '/v1/follows/$_dev'));
    await tester.runAsync(() => online!.change('Remove Anu from your followers', 'DELETE', '/v1/followers/$_anu'));
    service.offline = false;
    await tester.runAsync(online!.flush);
    expect(service.requests, contains('DELETE /v1/followers/$_anu'));
    online!.dispose();
  });

  testWidgets('what waits is not said to wait for the internet while there is internet', (tester) async {
    final service = people()..answers['PUT /v1/follows/$_dev'] = FakeService.error(500, 'internal');
    online = await signedIn(service);
    await tester.runAsync(() => online!.change('Accept Dev Shah', 'PUT', '/v1/follows/$_dev'));
    await open(tester, peoplePage());
    expect(find.textContaining('when you are back'), findsNothing);
    expect(
      find.text('“Accept Dev Shah” is waiting. Something went wrong at our end. It will be tried again.'),
      findsOneWidget,
    );
    online!.dispose();
  });

  testWidgets('who waits to be blocked, removed or unfollowed is no friend already', (tester) async {
    final error = FakeService.error(500, 'internal');
    final service = people()
      ..answers['PUT /v1/blocks/b4'] = error
      ..answers['DELETE /v1/followers/$_tom'] = error
      ..answers['DELETE /v1/follows/$_anu'] = error;
    online = await signedIn(service);
    await tester.runAsync(() async {
      await online!.change('Block Fatima', 'PUT', '/v1/blocks/b4');
      await online!.change('Remove Tom', 'DELETE', '/v1/followers/$_tom');
      await online!.change('Unfollow Anu', 'DELETE', '/v1/follows/$_anu');
    });
    await open(tester, peoplePage());
    for (final gone in ['Fatima Sheikh', 'Tom Ortega', 'Anu Kurian']) {
      expect(find.text(gone), findsNothing, reason: gone);
    }
    expect(find.text('Vishnu Menon'), findsOneWidget);
    online!.dispose();
  });

  testWidgets('with more friends than are read nobody is called new, and the cut is said', (tester) async {
    final service = people()
      ..answers['GET /v1/me/friends'] = {
        'items': [person(_tom, 'Tom Ortega')],
        'next': 'more',
      };
    online = await signedIn(service);
    await open(tester, peoplePage());
    expect(find.textContaining('wants to be friends'), findsNothing);
    expect(find.text('Not all your friends are listed. Everyone you added is under “You added”.'), findsOneWidget);
  });

  testWidgets('going back to People asks once', (tester) async {
    final service = people()..answers['GET /v1/me/following'] = page([]);
    online = await signedIn(service);
    await open(tester, peoplePage(), size: const Size(360, 800));
    service.asked.clear();
    await tester.scrollUntilVisible(find.text('You added 43'), 100, scrollable: find.byType(Scrollable).first);
    await hit(tester, find.text('You added 43'));
    Navigator.of(tester.element(find.byType(PeopleList))).pop();
    await tester.answer();
    await tester.pump(const Duration(seconds: 1));
    await tester.answer();
    expect(service.requests.where((r) => r == 'GET /v1/me/counts'), hasLength(1));
  });

  testWidgets('a follower is not shown as removed where the service cannot do it', (tester) async {
    final service = people()
      ..answers.remove('GET /v1/me/counts')
      ..answers['GET /v1/me/followers'] = page([
        {'id': _dev, 'handle': null, 'name': ''},
      ]);
    online = await signedIn(service);
    await open(tester, const PeopleList(PeopleKind.followers));
    await hit(tester, find.text('Remove'));
    expect(find.text('This is not possible right now. Please try again later.'), findsOneWidget);
    expect(find.text('Someone'), findsOneWidget);
    expect(service.requests.where((r) => r.startsWith('DELETE')), isEmpty);
  });

  testWidgets('the sentences about deleting and blocking say what happens', (tester) async {
    online = await signedIn(people());
    await open(tester, const AccountPage());
    await hit(tester, find.text('Delete account'));
    expect(
      find.textContaining('What your trainer has of yours is deleted from their phone when it is next connected.'),
      findsOneWidget,
    );
    await hit(tester, find.text('Keep it'));
    await open(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => block(context, id: _dev, name: 'Dev'),
          child: const Text('go'),
        ),
      ),
    );
    await hit(tester, find.text('go'));
    expect(
      find.text(
        'In the app you will not see each other’s plans or profile, and you are no longer friends. '
        'Signed out or on the website, anyone can still see a public profile.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a link to a profile opens it', (tester) async {
    online = await signedIn(people());
    const channel = MethodChannel('online');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => call.method == 'takeLink' ? 'u/anuk' : null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.show(
      Builder(
        builder: (context) => TextButton(onPressed: () => openSharedPlan(context), child: const Text('go')),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.answer();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.widget<PersonPage>(find.byType(PersonPage)).handle, 'anuk');
  });

  testWidgets('a code read from a link goes with the follow, and nowhere else', (tester) async {
    final service = people()
      ..answers['GET /v1/profiles/anuk'] = {
        ...person(_anu, 'Anu Kurian', handle: 'anuk'),
        'line': '',
        'town': '',
        'links': <Object>[],
        'follows': false,
        'follows_me': false,
      }
      ..answers['GET /v1/profiles/anuk/plans'] = page([])
      ..answers['PUT /v1/follows/$_anu'] = null;
    online = await signedIn(service);
    final logged = <String?>[];
    final print = debugPrint;
    debugPrint = (message, {wrapWidth}) => logged.add(message);
    addTearDown(() => debugPrint = print);
    await follow(tester, 'u/Anuk#$friendCode');
    final shared = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('online'), (call) async {
      if (call.method == 'shareText') shared.add(call.arguments);
      return null;
    });
    final page_ = tester.widget<PersonPage>(find.byType(PersonPage));
    expect((page_.handle, page_.code), ('anuk', friendCode));
    // Reading it does nothing yet: a link someone sends must not make friends by being opened.
    expect(service.requests.where((r) => r.startsWith('PUT')), isEmpty);
    await hit(tester, find.widgetWithText(BigButton, 'Add friend'));
    final put = service.asked.singleWhere((a) => a.method == 'PUT');
    expect(put.path, '/v1/follows/$_anu');
    expect(put.body, {'code': friendCode});
    // Nothing else carries it: no other address, no link sent on, no line in the log.
    final others = service.asked.where((a) => a != put);
    expect(others.where((a) => '${a.path} ${a.query} ${a.body}'.contains('0123456789abcdef')), isEmpty);
    await hit(tester, find.byTooltip('More'));
    await hit(tester, find.text('Send this profile'));
    expect(shared, [
      {'text': 'https://brawno.pages.dev/u/anuk'},
    ]);
    expect(logged.where((line) => line?.contains('0123456789abcdef') ?? false), isEmpty);

    // What is not a code is dropped, and so is one on a link that was typed or pasted.
    for (final bad in ['u/anuk#x', 'u/anuk#$friendCode.more', 'u/anuk#${friendCode}0', 'u/anuk#']) {
      await follow(tester, bad);
      final opened = tester.widget<PersonPage>(find.byType(PersonPage));
      expect((opened.handle, opened.code), ('anuk', null), reason: bad);
    }
    expect(readTyped('https://brawno.pages.dev/u/Anuk#$friendCode').handle, 'anuk');
  });

  testWidgets('no longer friends takes the tie away both ways', (tester) async {
    final service = people()
      ..answers['GET /v1/profiles/vishnu'] = {
        ...person(_anu, 'Vishnu Menon', handle: 'vishnu'),
        'line': '',
        'town': '',
        'links': <Object>[],
        'follows': true,
        'follows_me': true,
      }
      ..answers['GET /v1/profiles/vishnu/plans'] = page([])
      ..answers['DELETE /v1/follows/$_anu'] = null
      ..answers['DELETE /v1/followers/$_anu'] = null;
    online = await signedIn(service);
    await open(tester, const PersonPage('vishnu'));
    await hit(tester, find.byTooltip('More'));
    await hit(tester, find.text('Remove friend'));
    expect(find.text('No longer friends with Vishnu Menon?'), findsOneWidget);
    await hit(tester, find.widgetWithText(BigButton, 'Remove friend'));
    expect(service.requests, containsAll(['DELETE /v1/follows/$_anu', 'DELETE /v1/followers/$_anu']));
  });

  Map<String, Object?> vishnu({bool follows = true, bool followsMe = true}) => {
    ...person(_anu, 'Vishnu Menon', handle: 'vishnu'),
    'line': '',
    'town': '',
    'links': <Object>[],
    'follows': follows,
    'follows_me': followsMe,
  };

  testWidgets('the three dots send the profile and remove a follower', (tester) async {
    final service = people()
      ..answers['GET /v1/profiles/vishnu'] = vishnu(follows: false)
      ..answers['GET /v1/profiles/vishnu/plans'] = page([])
      ..answers['DELETE /v1/followers/$_anu'] = null;
    online = await signedIn(service);
    final calls = await open(tester, const PersonPage('vishnu'));
    await hit(tester, find.byTooltip('More'));
    await hit(tester, find.text('Send this profile'));
    expect(calls.single.arguments, {'text': 'https://brawno.pages.dev/u/vishnu'});
    await hit(tester, find.byTooltip('More'));
    await hit(tester, find.text('Say no'));
    expect(service.requests.where((r) => r.startsWith('DELETE')), isEmpty);
    await hit(tester, find.widgetWithText(BigButton, 'Say no'));
    expect(service.requests, contains('DELETE /v1/followers/$_anu'));
  });

  testWidgets('who does not follow me cannot be removed, and an older service says so', (tester) async {
    final service = people()
      ..answers['GET /v1/profiles/vishnu'] = vishnu(followsMe: false)
      ..answers['GET /v1/profiles/vishnu/plans'] = page([]);
    online = await signedIn(service);
    await open(tester, const PersonPage('vishnu'));
    await hit(tester, find.byTooltip('More'));
    expect(find.text('Say no'), findsNothing);
    await tester.pumpWidget(const SizedBox());

    service
      ..answers['GET /v1/profiles/vishnu'] = vishnu(follows: false)
      ..answers.remove('GET /v1/me/counts');
    await open(tester, const PersonPage('vishnu'));
    await hit(tester, find.byTooltip('More'));
    await hit(tester, find.text('Say no'));
    await hit(tester, find.widgetWithText(BigButton, 'Say no'));
    expect(find.text('This is not possible right now. Please try again later.'), findsOneWidget);
    expect(service.requests.where((r) => r.startsWith('DELETE')), isEmpty);
  });

  testWidgets('my own profile leads to my code', (tester) async {
    final service = people()
      ..answers['GET /v1/me/plans'] = page([])
      ..answers['GET /v1/me/following'] = page([]);
    online = await signedIn(service);
    await open(tester, ProfilePage(now: () => now), size: const Size(360, 800));
    await hit(tester, find.text('My code'));
    expect(find.byType(QrBox), findsOneWidget);
  });

  testWidgets('Settings says who is signed in and how many things are seen', (tester) async {
    final service = people()
      ..answers['GET /v1/me/shown'] = {
        'n': 3,
        'year': {'for': 'friends'},
        'lift': {'for': 'anyone'},
        'week': {'for': 'nobody'},
        'may_name': true,
      };
    online = await signedIn(service);
    await tester.runAsync(() => online!.ask((api) => api.me()));
    await tester.runAsync(() => refreshAccount(online!, now));
    await tester.runAsync(() => loadShown(online!));
    await open(tester, const SettingsPage());
    expect(find.text('Signed in with Google'), findsOneWidget);
    expect(find.text('Me'), findsOneWidget);
    expect(find.text('2 things'), findsOneWidget);
  });

  testWidgets('Account counts the blocked and deleting keeps as the quiet way', (tester) async {
    online = await signedIn(people());
    await open(tester, const AccountPage());
    expect(find.text('1'), findsOneWidget);
    expect(find.text('Your workouts stay on this phone, whatever you do here.'), findsOneWidget);
    await hit(tester, find.text('Delete account'));
    expect(find.text('Delete your account?'), findsOneWidget);
    await hit(tester, find.text('Keep it'));
    expect(online!.signedIn, isTrue);
  });

  Finder rules() => find.text('Saving means you accept the rules.', findRichText: true);

  testWidgets('the first profile says the rules, and they open', (tester) async {
    online = await signedIn(people());
    final calls = await open(tester, Scaffold(body: EditProfileForm(const Profile(id: FakeService.myId), first: true)));
    await hit(tester, rules());
    expect(calls.single.method, 'open');
    expect(calls.single.arguments, {'url': 'https://brawno.pages.dev/rules'});
  });

  testWidgets('where the rules cannot be opened, their address is said', (tester) async {
    online = await signedIn(people());
    await open(tester, const SettingsPage(), fails: true);
    await hit(tester, find.text('Rules'));
    expect(find.text('The rules could not be opened. They are at brawno.pages.dev/rules.'), findsOneWidget);
  });

  testWidgets('publishing says the rules', (tester) async {
    online = await signedIn(people()..answers['GET /v1/me/plans'] = page([]));
    const plan = Plan(title: 'Upper', about: '', author: '', place: Place.gym, days: 1, week: [], routines: []);
    final routine = await tester.core(
      () => saveRoutine([
        item('dumbbell-bench-press', [planned()]),
      ]),
    );
    await open(tester, PublishPage(plan, week: false, localId: routine));
    expect(find.text('Publishing means you accept the rules.', findRichText: true), findsOneWidget);
  });

  testWidgets('before a part is first turned on, the numbers that would be shown are there', (tester) async {
    final service = people()
      ..answers['GET /v1/me/shown'] = {
        'n': 0,
        'year': {'for': 'nobody'},
        'lift': {'for': 'nobody'},
        'week': {'for': 'nobody'},
        'may_name': false,
      };
    online = await signedIn(service);
    await tester.core(() async {
      await lifted(DateTime(2026, 11, 3, 18), exercise: 'barbell-squat', grams: 60000);
      await lifted(DateTime(2026, 12, 29, 18), exercise: 'barbell-squat', grams: 75000);
      await lifted(DateTime(2026, 12, 22, 18), exercise: 'barbell-squat', grams: 75000);
    });
    await open(tester, SeePage(now: () => now));
    final heard = tester.ensureSemantics();
    await hit(tester, find.text('My week'));
    expect(find.byType(DayBars), findsOneWidget);
    expect(find.textContaining('As it stands now'), findsNothing);
    expect(find.textContaining('This week:'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('This week: Tuesday done.')), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await hit(tester, find.text('One exercise over time'));
    await hit(tester, find.text('Who sees it'));
    expect(find.textContaining('75\u00a0kg now'), findsOneWidget);
    expect(find.text('Barbell squat'), findsOneWidget);
    expect(find.textContaining('from 60 kilograms'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('from 60 kilograms in November to 75 kilograms')), findsOneWidget);
    heard.dispose();
    expect(service.requests.where((r) => r.startsWith('PUT')), isEmpty);
  });

  test('a username is made from the name, and two more for one that is taken', () {
    const id = 'a1b2c3d4e5f60000000000000000000f';
    expect(handlesFrom('Meera Pillai', id), ['meera_pillai', 'meera_pillai_a1b2', 'meera_pillai_c3d4e5']);
    expect(handlesFrom(' 9 Lives! ', id).first, 'lives');
    expect(handlesFrom('അനു', id), ['lifter_a1b2', 'lifter_c3d4e5'], reason: 'other letters leave nothing');
    expect(handlesFrom('Al', id).first, 'lifter_a1b2', reason: 'too short for the service');
    expect(handlesFrom('x' * 50, id).every((h) => h.length <= 30), isTrue);
  });

  testWidgets('a first profile asks no face, and saves none until one is drawn', (tester) async {
    final service = people()..answers['PUT /v1/me/profile'] = FakeService.me();
    online = await signedIn(service);
    await open(tester, const Scaffold(body: EditProfileForm(Profile(id: FakeService.myId), first: true)));
    expect(find.byType(FacePicture), findsNothing, reason: 'the face is offered on the profile afterwards');
    await tester.enterText(find.byType(TextField).first, 'Me');
    await hit(tester, find.text('Save'));
    final sent = service.asked.firstWhere((a) => a.method == 'PUT').body! as Map;
    expect(sent, isNot(contains('avatar')));
  });

  testWidgets('a screen reader hears who, what they do today, whom a button follows and what the code is', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    online = await signedIn(people());
    await open(tester, peoplePage());
    expect(find.bySemanticsLabel(RegExp(r'Anu Kurian\s+Legs today')), findsOneWidget);
    expect(find.bySemanticsLabel('Accept Dev Shah'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await open(tester, const AddPage());
    expect(find.bySemanticsLabel(RegExp('Your code')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Or type theirs')), findsWidgets);
    handle.dispose();
  });

  testWidgets('at 320 by 568 with words twice as large nothing is cut off', (tester) async {
    for (final page in <Widget>[
      peoplePage(),
      const AddPage(),
      const PeopleList(PeopleKind.followers),
      const AccountPage(),
      const SettingsPage(),
    ]) {
      online = await signedIn(people());
      await open(tester, page, textScale: 2, size: const Size(320, 568));
      expect(tester.takeException(), isNull, reason: '$page');
      await tester.pumpWidget(const SizedBox());
    }
  });
}
