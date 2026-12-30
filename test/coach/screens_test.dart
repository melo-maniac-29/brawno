/// The coaching screens: what they show and send, and that they hold at a small width, with large
/// text and in both themes.
library;

import 'dart:async';
import 'dart:convert';

import 'package:fit_app/coach/accept_page.dart';
import 'package:fit_app/coach/client_page.dart';
import 'package:fit_app/coach/clients_page.dart';
import 'package:fit_app/coach/coach.dart';
import 'package:fit_app/coach/entries.dart';
import 'package:fit_app/week/week.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/coach/my_trainer_page.dart';
import 'package:fit_app/main.dart';
import 'package:fit_app/online/profile_page.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/week/today_page.dart';
import 'package:fit_app/week/week_page.dart';
import 'package:fit_app/you/you_tab.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../library_support.dart';
import '../online/fake.dart';
import '../support.dart';
import 'setup.dart';

Future<void> _narrow(WidgetTester tester, Widget page, {required bool dark, required double scale}) async {
  await tester.load(page, textScale: scale, dark: dark);
  tester.view.physicalSize = const Size(320, 700);
  await tester.answer();
}

/// Walks the whole of the page's list, so that every part of it is laid out.
Future<void> _through(WidgetTester tester) async {
  final list = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).hitTestable();
  for (var i = 0; i < 25 && list.evaluate().isNotEmpty; i++) {
    await tester.drag(list.first, const Offset(0, -400));
    await tester.pump();
  }
  await tester.answer();
}

FakeService _accepting() => FakeService()
  ..answers['POST /v1/coach/preview'] = {
    'code': code,
    'from': {'id': 'b0000000000000000000000000000000', 'name': 'Rahul'},
    'expires_at': 0,
  };

void main() {
  useRealStore();

  testWidgets('without the online part, nothing of coaching is anywhere', (tester) async {
    for (final page in [const Material(child: YouTab()), const Material(child: TodayPage()), const WeekPage()]) {
      await tester.load(page);
      for (final words in ['My trainer', 'My clients', 'Coach someone']) {
        expect(find.text(words), findsNothing);
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('You shows only what the person has, and nothing is asked for someone who has neither', (tester) async {
    final phone = await coachingPhone(tester);
    await tester.load(const Material(child: YouTab()));
    expect(find.text('My trainer'), findsNothing);
    expect(find.text('My clients'), findsNothing);
    await tester.core(() => phone.part.sync(pull: true));
    expect(phone.service.requests, isEmpty);
    await haveTrainer(tester, phone.part);
    await tester.answer();
    expect(find.text('My trainer'), findsOneWidget);
    expect(find.text('My clients'), findsNothing);
    await haveClients(tester, phone.part);
    await tester.answer();
    expect(find.text('My clients'), findsOneWidget);
  });

  testWidgets('accepting shows who and what, and shares nothing extra until turned on', (tester) async {
    final phone = await coachingPhone(tester, service: _accepting());
    Map<String, Object?>? sent;
    phone.service.answers['POST /v1/coach/accept'] = (Asked asked) {
      sent = asked.body! as Map<String, Object?>;
      return FakeService.error(404, 'not_found');
    };
    await tester.load(const AcceptPage(code: code));
    expect(find.text('Rahul wants to be your trainer.'), findsOneWidget);
    expect(phone.service.requests, ['POST /v1/coach/preview'], reason: 'nothing is shared by looking');
    expect(find.textContaining('keeps a copy of it on their phone'), findsOneWidget);
    await tester.hit(find.text('Body weight'));
    await tester.scrollUntilVisible(find.text('Accept'), 200);
    await tester.hit(find.text('Accept'));
    expect([sent!['history'], sent!['weight'], sent!['notes']], [false, true, false]);
    expect(find.text('This code does not work. Ask for a new one.'), findsOneWidget);
  });

  testWidgets('the trainer’s change is a calm line, and asking for it back is one tap on', (tester) async {
    final phone = await coachingPhone(tester);
    await haveTrainer(tester, phone.part);
    await tester.load(const Material(child: TodayPage()));
    final other = DateTime.now().weekday % 7;
    final day = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'][other];
    expect(find.text('Rahul changed $day'), findsOneWidget);
    expect(find.text('Was Legs, now Back and arms'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.hit(find.text('Rahul changed $day'));
    await tester.hit(find.text('Ask for it back'));
    expect(phone.part.changes.single.asked, isTrue);
    expect(find.text('Rahul changed $day'), findsNothing);
  });

  testWidgets('ending says what happens to what they have', (tester) async {
    final phone = await coachingPhone(tester);
    await haveTrainer(tester, phone.part);
    await tester.load(const MyTrainerPage());
    await tester.scrollUntilVisible(find.text('End coaching'), 200);
    await tester.hit(find.text('End coaching'));
    expect(
      find.text(
        'We delete our copy. Rahul’s app is told to delete theirs the next time it connects. '
        'We can’t undo what they saw or saved elsewhere.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('who needs a look comes first, in plain words and no red', (tester) async {
    final phone = await coachingPhone(tester);
    await haveClients(tester, phone.part, extra: 6);
    await tester.load(const ClientsPage());
    final names = [
      for (final text in tester.widgetList<Text>(find.byType(Text)))
        if (['Anu', 'Vishnu', 'Meera Krishnan'].contains(text.data)) text.data,
    ];
    // By Tuesday someone with every day planned has missed one.
    if (DateTime.now().weekday > 1) expect(names.first, 'Vishnu');
    await tester.enterText(find.byType(TextField), 'mee');
    await tester.answer();
    expect(find.text('Meera Krishnan'), findsOneWidget);
    expect(find.text('Anu'), findsNothing);
  });

  testWidgets('days without a workout are named, without calling them missed', (tester) async {
    final phone = await coachingPhone(tester);
    await haveClients(tester, phone.part);
    final everyDay = phone.part.clients.firstWhere((c) => c.name == 'Vishnu');
    DateTime day(int n) => daysFrom(weekStart(today()), 7)[n];
    expect(standing(everyDay, day(2)).words, 'No workout on Monday and Tuesday');
    expect(standing(everyDay, day(4)).words, 'No workout on 4 days');
  });

  testWidgets('another account sees none of it', (tester) async {
    final phone = await coachingPhone(tester);
    await haveClients(tester, phone.part);
    await tester.load(const ClientsPage());
    expect(find.text('Anu'), findsOneWidget);
    await tester.core(() async => phone.part.online.signOut());
    await tester.answer();
    expect(find.text('Anu'), findsNothing);
    expect(phone.part.clients, isEmpty);
  });

  testWidgets('a client’s week is changed with the sheets of one’s own, and waits offline', (tester) async {
    final phone = await coachingPhone(tester);
    await haveClients(tester, phone.part);
    phone.service.offline = true;
    await tester.load(const ClientPage('1', 'Anu'));
    expect(find.text('Body weight: 72.5 kg.'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Push').first, 200);
    await tester.hit(find.text('Push').first);
    await tester.hit(find.textContaining(RegExp(r'^Rest on \w+s$')));
    await tester.scrollUntilVisible(find.text('Your changes are waiting to be sent.'), -200);
    expect(phone.part.clients.firstWhere((c) => c.name == 'Anu').waiting, 1);
    expect(
      await tester.core(() => store.workouts(limit: 1)),
      isEmpty,
      reason: 'nothing of theirs is the trainer’s own',
    );
  });

  testWidgets('an answer that arrives after signing out changes nothing', (tester) async {
    final phone = await coachingPhone(tester);
    await haveTrainer(tester, phone.part);
    final late_ = Completer<Object?>();
    phone.service.answers['GET /v1/coach'] = late_.future;
    await tester.load(const MyTrainerPage());
    await tester.core(() async => phone.part.online.signOut());
    await tester.answer();
    late_.complete({
      'trainer': {
        'relation': '1',
        'person': {'id': 'b0000000000000000000000000000000', 'name': 'Rahul'},
        'from_ms': 0,
        'sharing': {'history': false, 'weight': false, 'notes': false},
      },
      'invites': <Object>[],
    });
    await tester.answer();
    expect(phone.part.mine, isNull);
    expect(await tester.core(() => store.coachMine(account: me)), isNull);
  });

  testWidgets('nothing goes to the trainer while a change of what they see is still waiting', (tester) async {
    final phone = await coachingPhone(tester);
    await haveTrainer(tester, phone.part);
    phone.service.offline = true;
    await tester.core(() => phone.part.share(history: false, weight: true, notes: false));
    phone.service.offline = false;
    phone.service.answers['PUT /v1/coach/sharing'] = FakeService.error(429, 'rate_limited');
    // Were anything asked about the trainer, this would let it go on to sending.
    phone.service.answers['GET /v1/coach'] = {
      'trainer': {
        'relation': '1',
        'person': {'id': 'b0000000000000000000000000000000', 'name': 'Rahul'},
        'from_ms': 0,
        'sharing': {'history': false, 'weight': true, 'notes': false},
      },
      'invites': <Object>[],
    };
    await tester.core(() => phone.part.sync(pull: true));
    await tester.answer();
    expect(phone.service.requests, contains('PUT /v1/coach/sharing'));
    expect(
      phone.service.requests.where(
        (r) => r.contains('/coach/sync') || r.contains('/coach/training') || r == 'GET /v1/coach',
      ),
      isEmpty,
    );
    phone.part.online.dispose();
  });

  testWidgets('a trainer’s link opens what accepting means, and nothing else does', (tester) async {
    final phone = await coachingPhone(tester, service: _accepting());
    var link = 'coach/short';
    const channel = MethodChannel('online');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => call.method == 'takeLink' ? link : null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.load(const Shell());
    Future<void> arrive() async {
      await messenger.handlePlatformMessage(
        'online',
        const StandardMethodCodec().encodeMethodCall(const MethodCall('link')),
        (_) {},
      );
      await tester.answer();
    }

    for (final bad in [link, 'coach/../me', 'coach/${code}0']) {
      link = bad;
      await arrive();
    }
    expect(find.byType(AcceptPage), findsNothing);
    link = 'coach/$code';
    await arrive();
    expect(find.text('Rahul wants to be your trainer.'), findsOneWidget);
    expect(phone.service.requests.where((r) => r.contains('accept')), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  for (final dark in [true, false]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('every coaching screen holds at 320 wide, ${dark ? 'dark' : 'light'}, text $scale', (tester) async {
        final phone = await coachingPhone(tester, service: _accepting());
        await haveTrainer(tester, phone.part, name: 'Rahul Venkataraman');
        await haveClients(tester, phone.part, extra: 6);
        for (final page in [
          const AcceptPage(),
          const AcceptPage(code: code),
          const MyTrainerPage(),
          const ClientsPage(),
          const ClientPage('1', 'Anu'),
          const Material(child: TodayPage()),
          const WeekPage(),
          const Material(child: YouTab()),
          const ProfilePage(),
        ]) {
          await _narrow(tester, page, dark: dark, scale: scale);
          await _through(tester);
          await tester.pumpWidget(const SizedBox());
        }
      });
    }
  }

  testWidgets('a trainer’s plan this version cannot read says to update', (tester) async {
    final phone = await coachingPhone(tester);
    await haveTrainer(tester, phone.part);
    await tester.load(const MyTrainerPage());
    expect(find.textContaining('Update Brawno'), findsNothing);
    final plan = {'format': 99, 'title': 'Strength', 'routines': <Object>[]};
    await tester.core(
      () => store.coachApply(
        account: me,
        answer: jsonEncode({
          'relation': '1',
          'seq': 3,
          'slots': [
            {
              'key': 'week',
              'version': 3,
              'author': 'trainer',
              'at': 0,
              'value': plan,
              'as_week': false,
              'was': null,
              'was_as_week': false,
              'asked': false,
            },
          ],
          'log': <Object>[],
          'lost': <Object>[],
          'weights': <Object>[],
        }),
        today: dateText(today()),
        nowMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    await tester.core(phone.part.load);
    await tester.answer();
    expect(find.text('Update Brawno to see this change.'), findsOneWidget);
  });

  testWidgets('ending offers only to end, and says what happens to what the trainer has', (tester) async {
    final phone = await coachingPhone(tester);
    await haveTrainer(tester, phone.part);
    await tester.load(const MyTrainerPage());
    await tester.scrollUntilVisible(find.text('End coaching'), 200);
    await tester.hit(find.text('End coaching'));
    expect(find.text(endWords('Rahul')), findsOneWidget);
    expect(find.textContaining('keep'), findsNothing);
  });

  testWidgets('what one has stands under You alone; the profile only offers what one has not', (tester) async {
    final phone = await coachingPhone(tester);
    Future<void> profile(List<String> shown) async {
      await tester.load(const Material(child: SingleChildScrollView(child: CoachStart())));
      for (final words in ['My trainer', 'My clients', 'I have a trainer’s code', 'Coach someone']) {
        expect(find.text(words), shown.contains(words) ? findsOneWidget : findsNothing, reason: words);
      }
      await tester.pumpWidget(const SizedBox());
    }

    await profile(['I have a trainer’s code', 'Coach someone']);
    await haveTrainer(tester, phone.part);
    await profile(['Coach someone']);
    await haveClients(tester, phone.part);
    await profile([]);
  });

  testWidgets('where notes are turned off, it says what stays', (tester) async {
    final phone = await coachingPhone(tester);
    await haveTrainer(tester, phone.part);
    await tester.load(const MyTrainerPage());
    expect(
      find.text(
        'Lines that repeat yours are removed. Your trainer’s own words about your notes stay until coaching ends.',
      ),
      findsOneWidget,
    );
  });
}
