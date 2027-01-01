// The pages of planned workouts: asking, being asked, the day itself, and the code typed in Add.
import 'package:fit_app/meet/make_page.dart';
import 'package:fit_app/meet/meet.dart';
import 'package:fit_app/meet/meet_page.dart';
import 'package:fit_app/meet/rows.dart';
import 'package:fit_app/online/add_page.dart';
import 'package:fit_app/online/links.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/people_page.dart';
import 'package:fit_app/plans/plan_row.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/team/session.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/week/today_page.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../library_support.dart' hide bench, planned;
import '../live_support.dart';
import '../online/fake.dart';
import '../online/plans.dart';
import '../progress_data.dart';
import '../support.dart';

const _me = FakeService.myId;
const _anu = 'b1000000000000000000000000000000';
const _id = 'c1000000000000000000000000000000';

class _Alerts implements MeetAlerts {
  @override
  Future<void> clear() async {}
  @override
  Future<void> set(List<MeetAlert> alerts) async {}
  @override
  Future<void> ask() async {}
}

void main() {
  useLiveModel();
  // A Wednesday at 12:00.
  final now = DateTime(2026, 12, 30, 12);
  final saturday = DateTime(2027, 1, 2, 18, 30);
  final tonight = DateTime(2026, 12, 30, 18, 30);

  const plan = <String, Object?>{
    'format': 1,
    'title': 'Legs',
    'place': 'gym',
    'days': 1,
    'routines': [
      {
        'name': 'Legs',
        'exercises': [
          {
            'id': 'dumbbell-bench-press',
            'sets': [
              {
                'count': 3,
                'reps': [8, 8],
                'rest': 90,
              },
            ],
          },
        ],
      },
    ],
  };

  Map<String, Object?> meet(DateTime at, {String host = _anu, String answer = 'seen', int? offset}) => {
    'id': _id,
    'host': {'id': host, 'name': host == _me ? 'Me' : 'Anu Kurian', 'handle': null},
    'starts': [
      [at.millisecondsSinceEpoch, offset ?? at.timeZoneOffset.inMinutes],
    ],
    'last_start': at.millisecondsSinceEpoch,
    'every': false,
    'version': 1,
    'plan_version': 1,
    'title': 'Legs',
    'people': [
      if (host != _me) {'id': _me, 'name': 'Me', 'handle': null, 'answer': answer},
      if (host == _me) {'id': _anu, 'name': 'Anu Kurian', 'handle': null, 'answer': 'new'},
    ],
    if (host == _me) 'code': 'K7MQ2XPAB',
  };

  late FakeService service;

  Future<void> phone(WidgetTester tester, List<Map<String, Object?>> found) async {
    clock = now.millisecondsSinceEpoch;
    service = FakeService()
      ..answers.addAll({
        'GET /v1/me': FakeService.me(),
        'GET /v1/me/inbox': {'now': now.millisecondsSinceEpoch, 'meets': found, 'more': false},
        for (final m in found) 'GET /v1/meets/$_id': {...m, 'plan': plan},
      });
    online = await signedIn(service);
    team = TeamSession(online!);
    meets = Meets(online!, alerts: _Alerts(), now: () => now);
    final (made, joined) = (meets!, team!);
    addTearDown(() {
      made.dispose();
      joined.dispose();
      meets = null;
      team = null;
      online = null;
    });
    await tester.core(meets!.sync);
  }

  Future<void> open(WidgetTester tester, Widget page, {double textScale = 1, Size size = const Size(360, 2000)}) async {
    await tester.show(page, textScale: textScale);
    tester.view.physicalSize = size;
    await tester.answer();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> hit(WidgetTester tester, Finder found) async {
    await tester.ensureVisible(found);
    await tester.pump();
    await tester.tap(found);
    await tester.answer();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('being asked: who, when, what, and one tap to answer', (tester) async {
    await phone(tester, [meet(saturday)]);
    await open(tester, const MeetPage(_id));
    expect(find.text('Anu Kurian asks you to train'), findsOneWidget);
    expect(find.text('Saturday at 18:30'), findsOneWidget);
    expect(find.text('What you will do'), findsOneWidget);
    service.answers['PUT /v1/meets/$_id/answer'] = meet(saturday, answer: 'yes');
    service.answers['GET /v1/me/inbox'] = {
      'now': now.millisecondsSinceEpoch,
      'meets': [meet(saturday, answer: 'yes')],
      'more': false,
    };
    await hit(tester, find.text('I’m in'));
    expect(service.requests, contains('PUT /v1/meets/$_id/answer'));
    expect(find.textContaining('You are coming.'), findsOneWidget);
    expect(find.text('I’m in'), findsNothing);
    expect(find.text('Change my answer'), findsOneWidget);
  });

  testWidgets('another country: their time beside mine', (tester) async {
    final offset = saturday.timeZoneOffset.inMinutes + 120;
    await phone(tester, [meet(saturday, offset: offset)]);
    await open(tester, const MeetPage(_id));
    expect(find.textContaining('20:30 for Anu'), findsOneWidget);
  });

  testWidgets('who asked sees the code, and who has not seen it', (tester) async {
    await phone(tester, [meet(saturday, host: _me)]);
    await open(tester, const MeetPage(_id));
    expect(find.text('You asked'), findsOneWidget);
    expect(find.text('Has not seen it yet'), findsOneWidget);
    expect(find.text('K7MQ 2XPA B'), findsOneWidget);
    expect(find.text('Change'), findsOneWidget);
    expect(find.text('Someone else? They type this code under Friends, Add.'), findsOneWidget);
  });

  testWidgets('asked and asking fit 320 by 568 with large words', (tester) async {
    for (final host in [_anu, _me]) {
      await phone(tester, [meet(saturday, host: host)]);
      await open(tester, const MeetPage(_id), textScale: 2, size: const Size(320, 568));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }
    await phone(tester, []);
    await open(tester, const MakePage(), textScale: 2, size: const Size(320, 568));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a new time says so, with the old one', (tester) async {
    await phone(tester, [meet(saturday, answer: 'yes')]);
    final later = meet(saturday.add(const Duration(hours: 1)), answer: 'new')..['version'] = 2;
    service.answers['GET /v1/me/inbox'] = {
      'now': now.millisecondsSinceEpoch,
      'meets': [later],
      'more': false,
    };
    service.answers['GET /v1/meets/$_id'] = {...later, 'plan': plan};
    await tester.core(() => meets!.sync(force: true));
    await open(tester, const MeetPage(_id));
    expect(find.text('Anu changed the time'), findsOneWidget);
    expect(find.textContaining('It was 18:30'), findsOneWidget);
    expect(find.text('I’m in'), findsOneWidget);
  });

  testWidgets('whoever asked can change the time instead of starting early', (tester) async {
    await phone(tester, [meet(tonight, host: _me)]);
    service.answers['GET /v1/me/friends'] = {'items': <Object>[], 'next': null};
    await open(tester, const MeetPage(_id));
    await hit(tester, find.widgetWithText(BigButton, 'Start together'));
    expect(find.text('You planned 18:30. If you start now, others can join when they come.'), findsOneWidget);
    expect(find.text('Wait'), findsOneWidget);
    await hit(tester, find.text('Change the time'));
    expect(find.byType(MakePage), findsOneWidget);
  });

  testWidgets('one that is gone is one page that tells nothing', (tester) async {
    await phone(tester, []);
    await open(tester, const MeetPage(_id));
    expect(find.widgetWithText(Headline, 'This one does not work any more'), findsOneWidget);
    expect(find.text('The workout is over, full or cancelled. Ask for a new code.'), findsOneWidget);
  });

  testWidgets('on the day Today shows it, and cancelling gives the day back exactly', (tester) async {
    await tester.core(() => saveRoutine([item(bench, List.filled(3, planned(reps: 8)))], name: 'Push'));
    await phone(tester, []);
    await open(tester, const Material(child: TodayPage()), size: const Size(360, 780));
    List<String> words() => [for (final t in tester.widgetList<Text>(find.byType(Text))) t.data ?? ''];
    final before = words();
    await tester.pumpWidget(const SizedBox.shrink());

    service.answers['GET /v1/me/inbox'] = {
      'now': now.millisecondsSinceEpoch,
      'meets': [meet(tonight, answer: 'yes')],
      'more': false,
    };
    await tester.core(() => meets!.sync(force: true));
    await open(tester, const Material(child: TodayPage()), size: const Size(360, 780));
    expect(find.text('At 18:30, with Anu'), findsOneWidget);
    expect(find.text('Start together'), findsOneWidget);
    expect(find.text('Who is coming'), findsOneWidget);
    expect(find.text('Something else'), findsOneWidget);

    service.answers['GET /v1/me/inbox'] = {'now': now.millisecondsSinceEpoch, 'meets': <Object>[], 'more': false};
    await tester.core(() => meets!.sync(force: true));
    await tester.answer();
    expect(find.text('Anu cancelled Legs at 18:30. Your own plan is back.'), findsOneWidget);
    await hit(tester, find.text('OK'));
    expect(words(), before);
  });

  testWidgets('on a day of rest and after today’s workout it stands, and gives the day back', (tester) async {
    await phone(tester, []);
    List<String> words() => [for (final t in tester.widgetList<Text>(find.byType(Text))) t.data ?? ''];
    Future<void> today(List<Object> found) async {
      service.answers['GET /v1/me/inbox'] = {'now': now.millisecondsSinceEpoch, 'meets': found, 'more': false};
      await tester.core(() => meets!.sync(force: true));
      await open(tester, const Material(child: TodayPage()), size: const Size(360, 780));
    }

    // A rest day, and then one whose workout is done already.
    final finished = <Future<void> Function()>[
      () async => tester.core(() => saveRoutine([item(bench, List.filled(3, planned(reps: 8)))], name: 'Push')),
      () async => tester.core(() => lifted(DateTime(2026, 12, 30, 8))),
    ];
    for (final prepare in finished) {
      await prepare();
      await today([]);
      final before = words();
      await tester.pumpWidget(const SizedBox.shrink());
      await today([meet(tonight, answer: 'yes')]);
      expect(find.text('At 18:30, with Anu'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await today([]);
      await hit(tester, find.text('OK'));
      expect(words(), before);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('the button says whom it asks, and more than 30 minutes early starting asks first', (tester) async {
    await phone(tester, [meet(tonight, answer: 'yes')]);
    Map<String, Object?> person(int n, String name) => {'id': 'd$n'.padRight(32, '0'), 'handle': null, 'name': name};
    service.answers['GET /v1/me/friends'] = {
      'items': [person(1, 'Anu Kurian'), person(2, 'Vishnu Menon'), person(3, 'Dev Shah')],
      'next': null,
    };
    await open(tester, const MakePage());
    expect(find.text('Get a code'), findsOneWidget);
    await hit(tester, find.text('Anu Kurian'));
    await hit(tester, find.text('Vishnu Menon'));
    expect(find.text('Ask Anu and Vishnu'), findsOneWidget);
    await hit(tester, find.text('Dev Shah'));
    expect(find.text('Ask 3 people'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await open(tester, const MeetPage(_id));
    await hit(tester, find.widgetWithText(BigButton, 'Start together'));
    expect(find.text('It is only 12:00'), findsOneWidget);
    expect(service.requests.where((r) => r.endsWith('/start')), isEmpty);
    expect(find.text('Change the time'), findsNothing);
    await hit(tester, find.text('Not yet'));
  });

  testWidgets('a weekly one says up to when it goes, and a full one can be done alone', (tester) async {
    final next = tonight.add(const Duration(days: 7));
    final weekly = meet(tonight, answer: 'yes')
      ..['every'] = true
      ..['starts'] = [
        for (final d in [tonight, next]) [d.millisecondsSinceEpoch, d.timeZoneOffset.inMinutes],
      ];
    await phone(tester, [weekly]);
    await open(tester, const MeetPage(_id));
    expect(find.textContaining('Planned up to Wednesday 6 January 2027'), findsOneWidget);
    service.answers['POST /v1/meets/$_id/start'] = FakeService.error(404, 'not_found');
    await hit(tester, find.widgetWithText(BigButton, 'Start together'));
    await hit(tester, find.text('Start now'));
    expect(find.text('This one is over.'), findsOneWidget);
    expect(find.text('Start on my own'), findsOneWidget);
  });

  testWidgets('being asked is read in order: who, day, time, who comes, the workout, then the answers', (tester) async {
    await phone(tester, [meet(saturday)]);
    final semantics = tester.ensureSemantics();
    await open(tester, const MeetPage(_id));
    final read = [for (final n in tester.semantics.simulatedAccessibilityTraversal()) '${n.label} ${n.value}']
        .join(' | ')
        .replaceAll('\n', ' ');
    var from = 0;
    for (final words in [
      'Anu Kurian asks you to train',
      'Saturday at 18:30',
      'Who',
      'What you will do',
      'I’m in',
      'Can’t make it',
    ]) {
      final at = read.indexOf(words, from);
      expect(at, greaterThanOrEqualTo(0), reason: '"$words" in: $read');
      from = at + words.length;
    }
    semantics.dispose();
  });

  testWidgets('under 18 there is one sentence, and nothing is asked of the service', (tester) async {
    clock = now.millisecondsSinceEpoch;
    service = FakeService()..answers['GET /v1/me'] = FakeService.me();
    online = await signedIn(service, adult: false);
    team = TeamSession(online!);
    meets = Meets(online!, alerts: _Alerts(), now: () => now);
    final (made, joined) = (meets!, team!);
    addTearDown(() {
      made.dispose();
      joined.dispose();
      meets = null;
      team = null;
      online = null;
    });
    await open(tester, const MakePage());
    expect(find.textContaining('18 and over'), findsOneWidget);
    await tester.core(meets!.sync);
    expect(service.requests, isEmpty);
  });

  testWidgets('a service that does not know them yet is said in words under People', (tester) async {
    await phone(tester, []);
    service.answers.remove('GET /v1/me/inbox');
    await open(tester, const Material(child: MeetRows()));
    expect(find.text('Planned workouts are not there yet. Update later.'), findsOneWidget);
  });

  testWidgets('People says who asks, and opens it', (tester) async {
    await phone(tester, [meet(saturday)]);
    await open(tester, const Material(child: MeetRows()));
    expect(find.text('Anu Kurian asks you to train'), findsOneWidget);
    await hit(tester, find.text('Legs, Saturday at 18:30'));
    expect(find.byType(MeetPage), findsOneWidget);
  });

  testWidgets('with a friend, planning a workout together is the band at the foot of Friends', (tester) async {
    await phone(tester, []);
    service.answers.addAll({
      'GET /v1/me/friends': {
        'items': [
          {'id': _anu, 'name': 'Anu Kurian', 'handle': null},
        ],
        'next': null,
      },
      'GET /v1/me/followers': {'items': <Object>[], 'next': null},
      'GET /v1/me/counts': {'following': 1, 'followers': 1, 'blocked': 0},
    });
    await open(tester, const PeoplePage(), size: const Size(360, 780));
    expect(find.descendant(of: find.byType(Band), matching: find.text('Plan a workout together')), findsOneWidget);
  });

  testWidgets('without internet Friends keeps its heading, and planning says the friends did not load', (tester) async {
    await phone(tester, []);
    service.offline = true;
    await open(tester, const PeoplePage(), size: const Size(360, 780));
    expect(find.widgetWithText(PageTitle, 'Friends'), findsOneWidget);
    expect(find.text('You are not connected to the internet.'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());

    await tester.core(() => saveRoutine([item(bench, List.filled(3, planned(reps: 8)))], name: 'Push'));
    await open(tester, const MakePage());
    expect(find.text('Your friends did not load. You get a code to send next.'), findsOneWidget);
    expect(find.textContaining('No friends yet'), findsNothing);
  });

  testWidgets('People takes the answer where it asks', (tester) async {
    await phone(tester, [meet(saturday)]);
    await open(tester, const Material(child: MeetRows()));
    service.answers['PUT /v1/meets/$_id/answer'] = meet(saturday, answer: 'yes');
    service.answers['GET /v1/me/inbox'] = {
      'now': now.millisecondsSinceEpoch,
      'meets': [meet(saturday, answer: 'yes')],
      'more': false,
    };
    await hit(tester, find.text('I’m in'));
    expect(service.asked.singleWhere((a) => a.path.endsWith('/answer')).body, containsPair('answer', 'yes'));
    expect(find.text('I’m in'), findsNothing);
    expect(find.text('Coming up'), findsOneWidget);
  });

  testWidgets('the days of a later date are not cut off with large words', (tester) async {
    await phone(tester, []);
    service.answers['GET /v1/me/friends'] = {'items': <Object>[], 'next': null};
    await open(tester, const MakePage(), textScale: 2, size: const Size(320, 568));
    await tester.scrollUntilVisible(find.text('A later date'), 100, scrollable: find.byType(Scrollable).first);
    await hit(tester, find.text('A later date'));
    expect(MediaQuery.textScalerOf(tester.element(find.byType(DatePickerDialog))).scale(10), 13);
  });

  testWidgets('without internet an answer is shown at once and said to go later', (tester) async {
    await phone(tester, [meet(saturday)]);
    await open(tester, const MeetPage(_id));
    service.offline = true;
    await hit(tester, find.text('I’m in'));
    expect(find.text('Sent when you are back.'), findsOneWidget);
    expect(find.textContaining('You are coming.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    online!.dispose();
  });

  testWidgets('cancelling the whole of one’s own asks first, with who sees it', (tester) async {
    await phone(tester, [meet(saturday, host: _me)]);
    service.answers['GET /v1/me/friends'] = {'items': <Object>[], 'next': null};
    await open(tester, MakePage(was: meets!.all.single));
    await hit(tester, find.text('Cancel the workout'));
    expect(find.text('Cancel Saturday at 18:30?'), findsOneWidget);
    expect(find.text('Anu sees it.'), findsOneWidget);
    await hit(tester, find.text('Keep it'));
    expect(service.requests.where((r) => r.startsWith('DELETE')), isEmpty);
  });

  testWidgets('all seven days are in sight, and time and date are rows of their own', (tester) async {
    await tester.core(() => saveRoutine([item(bench, List.filled(3, planned(reps: 8)))], name: 'Push'));
    await phone(tester, []);
    service.answers['GET /v1/me/friends'] = {'items': <Object>[], 'next': null};
    await open(tester, const MakePage(), size: const Size(360, 780));
    // Its word is narrower than its cell: 6 in from 18 puts it on the margin of 24.
    expect(tester.getTopLeft(find.text('Today')).dx, 18);
    expect(tester.getRect(find.text('5')).right, lessThanOrEqualTo(360));
    expect(tester.getRect(find.text('A later date')).top, greaterThan(tester.getRect(find.text('Time')).bottom));
    expect(find.text('1 exercise'), findsOneWidget);
  });

  testWidgets('on my own line I have not answered, and a move is said once on its page', (tester) async {
    await phone(tester, [meet(saturday, answer: 'yes')]);
    final later = meet(saturday.add(const Duration(hours: 1)), answer: 'new')..['version'] = 2;
    service.answers['GET /v1/me/inbox'] = {
      'now': now.millisecondsSinceEpoch,
      'meets': [later],
      'more': false,
    };
    service.answers['GET /v1/meets/$_id'] = {...later, 'plan': plan};
    await tester.core(() => meets!.sync(force: true));
    await open(tester, const MeetPage(_id));
    expect(find.text('Has not seen it yet'), findsNothing);
    expect(find.text('No answer yet'), findsOneWidget);
    expect(find.textContaining('moved Legs'), findsNothing);
  });

  testWidgets('saving a weekly one untouched keeps its dates, a cancelled one stays out', (tester) async {
    final third = tonight.add(const Duration(days: 14));
    final dates = [
      for (final d in [tonight, third]) [d.millisecondsSinceEpoch, d.timeZoneOffset.inMinutes],
    ];
    await phone(tester, [
      meet(tonight, host: _me)
        ..['every'] = true
        ..['starts'] = dates
        ..['last_start'] = third.millisecondsSinceEpoch,
    ]);
    service.answers['GET /v1/me/friends'] = {'items': <Object>[], 'next': null};
    await tester.core(() => meets!.open(meets!.all.single));
    await open(tester, MakePage(was: meets!.all.single));
    service.asked.clear();
    await hit(tester, find.text('Save the change'));
    final sent = service.asked.firstWhere((a) => a.method == 'PUT').body! as Map;
    expect(sent['starts'], dates);
  });

  testWidgets('a change in the hours after a date is saved, the time left as it is', (tester) async {
    final earlier = DateTime(2026, 12, 30, 9);
    await phone(tester, [meet(earlier, host: _me)]);
    service.answers['GET /v1/me/friends'] = {'items': <Object>[], 'next': null};
    await tester.core(() => meets!.open(meets!.all.single));
    await open(tester, MakePage(was: meets!.all.single));
    service.asked.clear();
    await hit(tester, find.text('Save the change'));
    expect(find.textContaining('That time is over'), findsNothing);
    final sent = service.asked.firstWhere((a) => a.method == 'PUT').body! as Map;
    expect((sent['starts'] as List).single, [earlier.millisecondsSinceEpoch, earlier.timeZoneOffset.inMinutes]);
  });

  testWidgets('before starting together the weights can be hidden, and a running workout is said to come along', (
    tester,
  ) async {
    const comes = 'Your workout comes with you. Nothing is lost.';
    final soon = DateTime(2026, 12, 30, 12, 10);
    await tester.core(() => saveRoutine([item(bench, List.filled(3, planned(reps: 8)))], name: 'Push'));
    await phone(tester, [meet(soon, answer: 'yes')]);
    await open(tester, const MeetPage(_id));
    await hit(tester, find.widgetWithText(BigButton, 'Start together'));
    expect(find.text('Hide my weights'), findsOneWidget);
    expect(find.text(comes), findsNothing);
    expect(service.requests.where((r) => r.endsWith('/start')), isEmpty);
    await hit(tester, find.text('Not now'));
    await tester.core(() => live.start(null));
    await hit(tester, find.widgetWithText(BigButton, 'Start together'));
    expect(find.text(comes), findsOneWidget);
    await hit(tester, find.text('Not now'));
  });

  testWidgets('without internet the workout on the phone can be started on one’s own', (tester) async {
    await phone(tester, [meet(tonight, answer: 'yes')]);
    await tester.core(() => meets!.open(meets!.all.single));
    await open(tester, const MeetPage(_id));
    service.offline = true;
    await hit(tester, find.widgetWithText(BigButton, 'Start together'));
    await hit(tester, find.text('Start now'));
    expect(find.text('You are not connected to the internet.'), findsOneWidget);
    expect(find.text('Start on my own'), findsOneWidget);
    await hit(tester, find.text('Not now'));
    await tester.pumpWidget(const SizedBox.shrink());
    online!.dispose();
  });

  testWidgets('a code of a planned workout typed in Add opens it, unanswered', (tester) async {
    await phone(tester, []);
    service.answers['POST /v1/meets/look'] = {
      'id': _id,
      'host': {'id': _anu, 'name': 'Anu Kurian', 'handle': null},
      'starts': [
        [saturday.millisecondsSinceEpoch, saturday.timeZoneOffset.inMinutes],
      ],
      'every': false,
      'version': 1,
      'plan': plan,
    };
    await open(tester, const AddPage(), size: const Size(360, 800));
    await tester.enterText(find.byType(TextField), 'k7mq 2xpab');
    await tester.pump();
    await hit(tester, find.text('Find'));
    expect(find.byType(MeetPage), findsOneWidget);
    expect(find.widgetWithText(BigButton, 'I’m in'), findsOneWidget);
    expect(service.requests, isNot(contains('PUT /v1/meets/$_id/answer')));
  });

  testWidgets('the link to send holds the code, which stays on the page', (tester) async {
    await phone(tester, [meet(saturday, host: _me)]);
    final shared = <Object?>[];
    const channel = MethodChannel('online');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'shareText') shared.add((call.arguments as Map)['text']);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    await open(tester, const MeetPage(_id));
    expect(find.byType(BigCode), findsOneWidget);
    await hit(tester, find.text('Send the link'));
    expect(shared.single, contains('https://brawno.pages.dev/w/K7MQ2XPAB'));
  });

  testWidgets('a link to a planned workout opens the same page as typing its code', (tester) async {
    await phone(tester, []);
    service.answers['POST /v1/meets/look'] = {
      'id': _id,
      'host': {'id': _anu, 'name': 'Anu Kurian', 'handle': null},
      'starts': [
        [saturday.millisecondsSinceEpoch, saturday.timeZoneOffset.inMinutes],
      ],
      'every': false,
      'version': 1,
      'plan': plan,
    };
    const channel = MethodChannel('online');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'takeLink' ? 'w/k7mq2xpab' : null,
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    await open(
      tester,
      Builder(
        builder: (context) => TextButton(onPressed: () => openSharedPlan(context), child: const Text('go')),
      ),
      size: const Size(360, 800),
    );
    await hit(tester, find.text('go'));
    expect(find.byType(MeetPage), findsOneWidget);
    expect(find.widgetWithText(BigButton, 'I’m in'), findsOneWidget);
    final look = service.asked.singleWhere((a) => a.path == '/v1/meets/look');
    expect(look.body, {'code': 'K7MQ2XPAB'});
  });

  test('a pasted link to a planned workout is read as its code', () {
    for (final pasted in ['https://brawno.pages.dev/w/K7MQ2XPAB', 'brawno://w/k7mq2xpab/']) {
      expect(readTyped(pasted).meet, 'K7MQ2XPAB', reason: pasted);
    }
  });

  testWidgets('with no workout of one’s own, a ready one can be planned, and is not kept', (tester) async {
    await phone(tester, []);
    service.answers['GET /v1/me/friends'] = {'items': <Object>[], 'next': null};
    await open(tester, const MakePage());
    await hit(tester, find.text('Choose a workout'));
    expect(find.text('Single workouts'), findsOneWidget);
    await hit(tester, find.byType(WorkoutRow).first);
    await hit(tester, find.text('Get a code'));
    final put = service.asked.singleWhere((a) => a.method == 'PUT' && a.path.startsWith('/v1/meets/'));
    final sent = (put.body! as Map)['plan'] as Map;
    expect((sent['routines'] as List).single['exercises'], isNotEmpty);
    await tester.runAsync(() async => expect(await store.routines(), isEmpty));
  });

  testWidgets('a ticked friend’s shared workout can be planned', (tester) async {
    await phone(tester, []);
    service.answers.addAll({
      'GET /v1/me/friends': {
        'items': [
          {'id': _anu, 'name': 'Anu Kurian', 'handle': 'asha'},
        ],
        'next': null,
      },
      'GET /v1/profiles/asha/plans': {
        'items': [
          summary(title: 'Ten minutes of legs', uses: 3),
          summary(
            id: 'p1111111111111111111111111111111',
            title: 'A whole week',
            days: 2,
            week: [0, 0, null, null, null, null, null],
          ),
        ],
        'next': null,
      },
      'GET /v1/plans/p0000000000000000000000000000000': detail(summary(title: 'Ten minutes of legs')),
    });
    await open(tester, const MakePage());
    await hit(tester, find.text('Anu Kurian'));
    await hit(tester, find.text('Choose a workout'));
    await hit(tester, find.text('Shared by Anu'));
    expect(find.text('A whole week'), findsNothing);
    await hit(tester, find.text('Ten minutes of legs'));
    expect(find.text('Legs'), findsOneWidget);
    await hit(tester, find.text('Ask Anu'));
    final put = service.asked.singleWhere((a) => a.method == 'PUT' && a.path.startsWith('/v1/meets/'));
    expect((((put.body! as Map)['plan'] as Map)['routines'] as List).single['name'], 'Legs');
  });

  testWidgets('one date of a weekly one is moved from its page, and the heading says when it usually is', (
    tester,
  ) async {
    final dates = [for (var i = 0; i < 3; i++) saturday.add(Duration(days: 7 * i))];
    Map<String, Object?> weekly(List<DateTime> at) => meet(at.first, host: _me)
      ..['every'] = true
      ..['starts'] = [
        for (final d in at) [d.millisecondsSinceEpoch, d.timeZoneOffset.inMinutes],
      ]
      ..['last_start'] = at.last.millisecondsSinceEpoch;
    await phone(tester, [weekly(dates)]);
    await open(tester, const MeetPage(_id));
    await hit(tester, find.text('Move only this date'));
    await hit(tester, find.text('3'));
    await hit(tester, find.text('OK'));
    await hit(tester, find.text('OK'));
    expect(find.text('Move to tomorrow at 18:30?'), findsNothing);
    expect(find.textContaining('Only this date moves.'), findsOneWidget);
    final moved = [dates[0].add(const Duration(days: 1)), dates[1], dates[2]];
    // The service has it at the new time only once it was asked.
    service.answers['PUT /v1/meets/$_id'] = (dynamic _) {
      service.answers['GET /v1/meets/$_id'] = {...weekly(moved), 'plan': plan};
      service.answers['GET /v1/me/inbox'] = {
        'now': now.millisecondsSinceEpoch,
        'meets': [weekly(moved)],
        'more': false,
      };
      return {...weekly(moved), 'plan': plan};
    };
    await hit(tester, find.text('Move it'));
    final put = service.asked.firstWhere((a) => a.method == 'PUT' && (a.body! as Map)['moving'] != null);
    expect((put.body! as Map)['moving'], dates[0].millisecondsSinceEpoch);
    expect(find.text('Sunday\n18:30'), findsOneWidget);
    expect(find.textContaining('Moved, this date only. Otherwise every Saturday at 18:30'), findsOneWidget);
  });

  testWidgets('Today says who has started, and the button stays', (tester) async {
    final started = meet(tonight, answer: 'yes')
      ..['started'] = [
        [tonight.millisecondsSinceEpoch, _anu],
        [saturday.millisecondsSinceEpoch, _me],
      ];
    await phone(tester, [started]);
    await open(tester, const Material(child: TodayPage()), size: const Size(360, 800));
    expect(find.text('Anu has started.'), findsOneWidget);
    expect(find.widgetWithText(BigButton, 'Start together'), findsOneWidget);
  });

  testWidgets('Today lists what a workout together holds; without internet what the phone knew, or one line', (
    tester,
  ) async {
    const line = 'The exercises did not load. They show here once you are connected to the internet.';
    await phone(tester, [meet(tonight, answer: 'yes')]);
    await open(tester, const Material(child: TodayPage()), size: const Size(360, 800));
    expect(find.text('Dumbbell press'), findsOneWidget);
    expect(find.text('3 sets of 8'), findsOneWidget);
    expect(find.text(line), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());

    // What was asked for once is on the phone.
    service.offline = true;
    await open(tester, const Material(child: TodayPage()), size: const Size(360, 800));
    expect(find.text('Dumbbell press'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());

    service.offline = false;
    await phone(tester, [meet(tonight, answer: 'yes')..['id'] = 'c2000000000000000000000000000000']);
    service.offline = true;
    await open(tester, const Material(child: TodayPage()), size: const Size(360, 800));
    expect(find.text('Dumbbell press'), findsNothing);
    expect(find.text(line), findsOneWidget);
    expect(find.widgetWithText(BigButton, 'Start together'), findsOneWidget);
  });
}
