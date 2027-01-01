/// The coaching screens: what they show and send, and that they hold at a small width, with large
/// text and in both themes.
library;

import 'dart:async';
import 'dart:convert';

import 'package:fit_app/coach/accept_page.dart';
import 'package:fit_app/coach/client_page.dart';
import 'package:fit_app/coach/clients_page.dart';
import 'package:fit_app/ui/face.dart';
import 'package:fit_app/coach/coach.dart';
import 'package:fit_app/coach/entries.dart';
import 'package:fit_app/coach/give_page.dart';
import 'package:fit_app/week/week.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/coach/my_trainer_page.dart';
import 'package:fit_app/main.dart';
import 'package:fit_app/online/profile_page.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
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

  // The rows stand on the Friends tab.
  testWidgets('only what the person has is shown, and nothing is asked for someone who has neither', (tester) async {
    final phone = await coachingPhone(tester);
    await tester.load(const Material(child: CoachRows()));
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
    expect(find.text('Rahul wants to be your trainer'), findsOneWidget);
    expect(phone.service.requests, ['POST /v1/coach/preview'], reason: 'nothing is shared by looking');
    expect(find.text('Their app keeps a copy on their phone.'), findsOneWidget);
    expect(find.textContaining('told to erase'), findsNothing);
    await tester.scrollUntilVisible(
      find.textContaining('Then Rahul’s copy is deleted, on their phone when it is next connected.'),
      100,
    );
    await tester.scrollUntilVisible(find.text('Body weight'), 100);
    await tester.hit(find.text('Body weight'));
    await tester.hit(find.text('Yes, be my trainer'));
    expect([sent!['history'], sent!['weight'], sent!['notes']], [false, true, false]);
    expect(find.text('This code does not work. Ask for a new one.'), findsOneWidget);
  });

  testWidgets('the trainer’s change is a calm line, and asking for it back is one tap on', (tester) async {
    final phone = await coachingPhone(tester);
    await haveTrainer(tester, phone.part);
    await tester.load(const Scaffold(body: TodayPage()));
    final other = DateTime.now().weekday % 7;
    final day = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'][other];
    expect(find.text('Rahul changed $day'), findsOneWidget);
    expect(find.text('Back and arms instead of Legs'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.hit(find.text('Rahul changed $day'));
    expect(find.text('It was Legs.'), findsOneWidget);
    expect(find.text('Every week'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^Back and arms, \d+ min$')), findsOneWidget);
    expect(find.text('See the workout'), findsOneWidget);
    await tester.hit(find.text('Ask for the old one back'));
    expect(phone.part.changes.single.asked, isTrue);
    expect(find.text('Rahul will see that you asked.'), findsOneWidget);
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
        'Rahul sees nothing more of your training, and Rahul’s copy is deleted, on their phone when it is next connected. '
        'What Rahul wrote down elsewhere we cannot delete. Your plan stays as it is.',
      ),
      findsOneWidget,
    );
    expect(find.text('Go on with Rahul'), findsOneWidget);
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

  testWidgets('a day gone by without a workout is named, from two on counted, and never called missed', (tester) async {
    final phone = await coachingPhone(tester);
    await haveClients(tester, phone.part);
    final everyDay = phone.part.clients.firstWhere((c) => c.name == 'Vishnu');
    DateTime day(int n) => daysFrom(weekStart(today()), 7)[n];
    expect(standing(everyDay, day(1)).words, 'No workout on Monday yet');
    expect(standing(everyDay, day(4)).words, '4 workouts not done yet');
  });

  testWidgets('the list draws a client’s avatar where they have one', (tester) async {
    final phone = await coachingPhone(tester);
    final face = const Face().code;
    Map<String, Object?> client(int n, String name, {String? avatar}) => {
      'relation': '$n',
      'person': {'id': '$n' * 32, 'name': name, 'avatar': ?avatar},
      'from_ms': 0,
      'sharing': {'history': false, 'weight': false, 'notes': false},
      'summary': {'last_trained': null, 'week_of': null, 'planned': 0, 'done': 0},
    };
    phone.service.answers['GET /v1/clients'] = {
      'items': [client(1, 'Anu', avatar: face), client(2, 'Vishnu')],
      'next': null,
      'active': 2,
    };
    phone.service.answers['GET /v1/coach/invites'] = {'items': <Object>[]};
    phone.service.answers['GET /v1/coach'] = {'invites': <Object>[]};
    await tester.load(const ClientsPage());
    await tester.answer();
    // Anu's own face, and Vishnu's ready one.
    expect(tester.widgetList<FacePicture>(find.byType(FacePicture)).map((f) => f.code), [face, readyFace('2' * 32)]);
  });

  testWidgets('another account sees none of it', (tester) async {
    final phone = await coachingPhone(tester);
    await haveClients(tester, phone.part);
    await tester.load(const ClientsPage());
    expect(find.text('Anu'), findsOneWidget);
    expect(
      find.textContaining('Workout planned', findRichText: true),
      findsOneWidget,
      reason: 'what the marks of a week mean',
    );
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
    expect(find.textContaining(RegExp(r'Body weight: 72\.5 kg, [^.]+\.')), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Push').first, 200);
    await tester.hit(find.text('Push').first);
    await tester.hit(find.textContaining(RegExp(r'^Rest on \w+s$')));
    await tester.scrollUntilVisible(find.text('Your changes go out when you are connected.'), 100);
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
    expect(find.text('Rahul wants to be your trainer'), findsOneWidget);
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
        'Your notes are removed there. Your trainer’s own words about them stay until coaching ends.',
        skipOffstage: false,
      ),
      findsOneWidget,
    );
  });

  testWidgets('a phone not connected for 7 days is never missed', (tester) async {
    final monday = weekStart(today());
    CoachClient last(int weeksAgo) => CoachClient(
      relation: '1',
      account: me,
      name: 'Sofia',
      fromMs: 0,
      weekOf: dateText(DateTime(monday.year, monday.month, monday.day - 7 * weeksAgo)),
      planned: 0x7f,
      done: 0,
      asks: 0,
      waiting: 0,
    );
    // Sunday of this week: every earlier day would be missed, were anything known.
    final now = daysFrom(monday, 7)[6];
    final since = DateTime(monday.year, monday.month, monday.day - 8);
    expect(standing(last(2), now).words, 'Did not send anything since ${since.day} ${monthName(since, now)}');
    expect(standing(last(1), now).words, 'Nothing from this week yet');
    expect(standing(last(0), now).words, '6 workouts not done yet');
    expect(standing(last(0), now).rank, lessThan(standing(last(2), now).rank));
  });

  testWidgets('two asks at once each have their own answer, and stand first', (tester) async {
    final phone = await coachingPhone(tester);
    await haveClients(tester, phone.part);
    phone.service.offline = true;
    final (first, second) = await haveAsks(tester, phone.part);
    await tester.load(const ClientsPage());
    expect(find.textContaining(RegExp('^Wants .*back\$')), findsOneWidget);
    await tester.load(const ClientPage('1', 'Anu'));
    expect(find.text('Anu asks'), findsOneWidget);
    expect(find.text('$first back as it was: a rest day.'), findsOneWidget);
    expect(find.text('$second back as it was: a rest day.'), findsOneWidget);
    expect(find.text('Give it back'), findsNWidgets(2));
    await tester.hit(find.text('Keep my change').first);
    expect(find.text('Give it back'), findsOneWidget);
    await tester.hit(find.text('Give it back'));
    expect(find.text('Anu asks'), findsNothing);
  });

  testWidgets('a plan given while the client trains does not touch the running workout', (tester) async {
    final phone = await coachingPhone(tester);
    await haveTrainer(tester, phone.part);
    final before = await tester.core(() async {
      final week = (await store.weeks()).firstWhere((w) => w.active);
      await store.startWorkout(
        routineId: week.days[today().weekday - 1]!,
        nowMs: DateTime.now().millisecondsSinceEpoch,
      );
      return store.activeWorkout();
    });
    await givePlan(tester, phone.part, 'Another', 'Something new');
    final after = await tester.core(store.activeWorkout);
    expect((after!.id, after.name), (before!.id, before.name));
    expect(
      [for (final e in after.exercises) (e.exercise.id, e.sets.length)],
      [for (final e in before.exercises) (e.exercise.id, e.sets.length)],
    );
    final names = await tester.core(() async => weekNames((await activeWeek())!, (await loadRoutines()).byId));
    expect(names[today().weekday - 1], 'Something new');
  });

  testWidgets('forty clients hold at the smallest screen with text twice as large', (tester) async {
    final phone = await coachingPhone(tester);
    await haveClients(tester, phone.part, extra: 37);
    await tester.load(const ClientsPage(), textScale: 2);
    tester.view.physicalSize = const Size(320, 568);
    await tester.answer();
    expect(phone.part.clients, hasLength(40));
    await tester.scrollUntilVisible(
      find.text('Client 36'),
      200,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 200,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a change to a day that changed underneath is not saved over it', (tester) async {
    final phone = await coachingPhone(tester);
    await haveClients(tester, phone.part);
    phone.service.offline = true;
    await tester.load(const ClientPage('1', 'Anu'));
    await tester.scrollUntilVisible(find.text('Push').first, 200);
    await tester.hit(find.text('Push').first);
    await tester.core(() => clientChanged(phone.part, today().weekday - 1, 'Their own'));
    await tester.answer();
    await tester.hit(find.textContaining(RegExp(r'^Rest on \w+s$')));
    expect(find.textContaining('nothing was saved'), findsOneWidget);
    expect(phone.part.clients.firstWhere((c) => c.name == 'Anu').waiting, 0);
    expect(find.text('Their own'), findsOneWidget);
  });

  testWidgets('the screen reader hears a client and a day in one piece', (tester) async {
    final handle = tester.ensureSemantics();
    final phone = await coachingPhone(tester);
    await haveClients(tester, phone.part);
    await tester.load(const ClientsPage());
    expect(
      find.bySemanticsLabel(
        RegExp(
          r'^Vishnu, (No workout on \w+ yet|\d workouts not done yet|0 of 7 done).*planned Monday, .* and Sunday, none done$',
        ),
      ),
      findsOneWidget,
    );
    await tester.load(const ClientPage('1', 'Anu'));
    final day = weekdayNames[today().weekday - 1];
    expect(find.bySemanticsLabel(RegExp('^$day, Push, \\d+ minutes, every week, done\$')), findsOneWidget);
    handle.dispose();
  });

  testWidgets('another plan is given by a question that names both, and says when', (tester) async {
    final phone = await coachingPhone(tester);
    await haveClients(tester, phone.part);
    phone.service.offline = true;
    await tester.load(const ClientPage('1', 'Anu'));
    await tester.scrollUntilVisible(find.text('Give another plan'), 200);
    await tester.hit(find.text('Give another plan'));
    expect(find.text('A plan for Anu'), findsOneWidget);
    final plan = find.textContaining(RegExp(r', \d\sdays$'));
    for (var i = 0; i < 20 && plan.evaluate().isEmpty; i++) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -200));
      await tester.answer();
    }
    final title = tester.widget<Text>(plan.first).data!;
    await tester.hit(plan.first);
    expect(find.text('Give Anu this plan?'), findsOneWidget);
    expect(find.text('“$title” starts when Anu’s phone is next connected.'), findsOneWidget);
    expect(find.text('“My week” is kept in Anu’s plans. What Anu did stays.'), findsOneWidget);
    await tester.hit(find.text('Give it'));
    expect(phone.part.clients.firstWhere((c) => c.name == 'Anu').waiting, 1);
  });

  testWidgets('a code written in groups can be typed with its spaces', (tester) async {
    final phone = await coachingPhone(tester, service: _accepting());
    await tester.load(const AcceptPage());
    await tester.enterText(
      find.byType(TextField),
      '${code.substring(0, 4)} ${code.substring(4, 8)} ${code.substring(8)}',
    );
    await tester.answer();
    await tester.hit(find.text('Continue'));
    expect(phone.service.requests, ['POST /v1/coach/preview']);
    expect(find.text('Rahul wants to be your trainer'), findsOneWidget);
  });

  testWidgets('a change for one date says which date', (tester) async {
    final phone = await coachingPhone(tester);
    await haveTrainer(tester, phone.part);
    final date = today().add(const Duration(days: 1));
    await haveDateChanged(tester, phone.part, date, 'Easy day');
    await tester.load(const MyTrainerPage());
    await tester.hit(find.textContaining('Easy day instead of'));
    expect(find.text('${date.day} ${monthName(date, today())}'), findsOneWidget);
    expect(find.text('Every week'), findsNothing);
  });

  testWidgets('what the trainer sees is said as the frame says it', (tester) async {
    final phone = await coachingPhone(tester);
    await haveTrainer(tester, phone.part);
    await tester.load(const MyTrainerPage());
    expect(
      find.text('Your name and profile, your plan, the days you change in it, and the workouts you finish.'),
      findsOneWidget,
    );
  });

  testWidgets('a service without coaching is said once, and nothing is offered that cannot be done', (tester) async {
    // It answers 404 to everything of coaching.
    final phone = await coachingPhone(tester);
    await tester.load(const ClientsPage());
    expect(find.text(noCoaching), findsOneWidget);
    expect(find.textContaining('not there any more'), findsNothing);
    expect(find.textContaining('Invite'), findsNothing);
    await tester.load(const MyTrainerPage());
    expect(find.text(noCoaching), findsOneWidget);
    expect(find.textContaining('not there any more'), findsNothing);
    expect(phone.part.clients, isEmpty);
  });

  testWidgets('a client who has ended it is said to be gone, not missing', (tester) async {
    final phone = await coachingPhone(tester);
    await haveClients(tester, phone.part);
    phone.service.answers.addAll({
      'GET /v1/coach': {'invites': <Object>[]},
      'GET /v1/clients': {'items': <Object>[], 'next': null, 'active': 0},
      'GET /v1/coach/invites': {'items': <Object>[]},
    });
    await tester.load(const ClientPage('1', 'Anu'));
    expect(find.text('Coaching with them has ended.'), findsOneWidget);
    expect(find.textContaining('not there any more'), findsNothing);
  });

  testWidgets('ending a coaching that has ended already just ends it', (tester) async {
    final phone = await coachingPhone(tester);
    await haveClients(tester, phone.part);
    // Nothing answers, so the end is answered 404: it is gone at the service.
    await tester.core(() => phone.part.drop(phone.part.clients.firstWhere((c) => c.name == 'Anu')));
    expect(phone.part.clients.map((c) => c.name), isNot(contains('Anu')));
  });

  CoachClient listed({int? from, int weeks = 0, int asks = 0, int waiting = 0, int done = 0}) {
    final monday = weekStart(today());
    return CoachClient(
      relation: '1',
      account: me,
      name: 'Sofia',
      fromMs: daysFrom(monday, 7)[from ?? 0].millisecondsSinceEpoch,
      weekOf: dateText(DateTime(monday.year, monday.month, monday.day + 7 * weeks)),
      planned: 0x7f,
      done: done,
      asks: asks,
      waiting: waiting,
    );
  }

  test('days from before coaching began are not counted against anyone', () {
    final friday = daysFrom(weekStart(today()), 7)[4];
    expect(standing(listed(from: 3), friday).words, 'No workout on Thursday yet');
    expect(standing(listed(from: 3, done: 1 << 3), friday).words, '1 of 4 done');
  });

  test('a client a week ahead is not said to be silent, and a new week is not sunk to the bottom', () {
    final now = daysFrom(weekStart(today()), 7)[6];
    expect(standing(listed(weeks: 1), now).words, 'Nothing from this week yet');
    for (final weeks in [-1, -3, 1]) {
      expect(standing(listed(weeks: weeks), now).rank, 20, reason: '$weeks');
    }
  });

  test('days not done say what they are counted from, when nothing as new has come', () {
    final monday = weekStart(today());
    final friday = daysFrom(monday, 7)[4];
    CoachClient with_(int? lastDay, {int done = 0}) => CoachClient(
      relation: '1',
      account: 'a',
      name: 'Anu',
      fromMs: 0,
      lastTrained: lastDay == null ? null : daysFrom(monday, 7)[lastDay].millisecondsSinceEpoch,
      weekOf: dateText(monday),
      planned: 1 << 1 | 1 << 3,
      done: done,
      asks: 0,
      waiting: 0,
    );
    expect(countedFrom(with_(1, done: 1 << 1), friday), 'Counted from their last workout here, Tuesday.');
    expect(countedFrom(with_(null), friday), 'No workout from their phone yet.');
    // Something newer than the open day has come: it was not done.
    expect(countedFrom(with_(3, done: 1 << 3), friday), isNull);
    expect(countedFrom(with_(3, done: 1 << 1 | 1 << 3), friday), isNull);
  });

  test('an ask shows in the list before the client is opened', () {
    final now = today();
    expect(standing(listed(asks: 0x80 | 1 << 3), now), (words: 'Wants Thursday back', rank: 0));
    expect(standing(listed(asks: 0x80), now).words, 'Wants the old plan back');
    // An answer that waits to be sent.
    expect(standing(listed(asks: 0x80, waiting: 1), now).rank, isNot(0));
  });

  testWidgets('a day that is on another day too says so', (tester) async {
    final phone = await coachingPhone(tester);
    await haveClients(tester, phone.part);
    final day = today().weekday - 1;
    final other = (day + 1) % 7;
    await tester.core(() => clientChanged(phone.part, day, 'Twice', also: other));
    phone.service.offline = true;
    await tester.load(const ClientPage('1', 'Anu'));
    await tester.scrollUntilVisible(find.text('Twice').first, 200);
    await tester.hit(find.text('Twice').first);
    expect(find.textContaining('Also on ${weekdayNames[other]}s'), findsOneWidget);
  });

  testWidgets('a plan is not given over a change that came in while it was looked for', (tester) async {
    final phone = await coachingPhone(tester);
    await haveClients(tester, phone.part);
    phone.service.offline = true;
    await tester.load(const ClientPage('1', 'Anu'));
    await tester.scrollUntilVisible(find.text('Give another plan'), 200);
    await tester.hit(find.text('Give another plan'));
    await tester.core(() => clientChanged(phone.part, today().weekday - 1, 'Their own'));
    final plan = find.textContaining(RegExp(r', \d\sdays$'));
    for (var i = 0; i < 20 && plan.evaluate().isEmpty; i++) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -200));
      await tester.answer();
    }
    await tester.hit(plan.first);
    await tester.hit(find.text('Give it'));
    expect(find.textContaining('nothing was saved'), findsOneWidget);
    expect(phone.part.clients.firstWhere((c) => c.name == 'Anu').waiting, 0);
  });

  testWidgets('a plan of the same name as theirs is given under another, so theirs is kept', (tester) async {
    final phone = await coachingPhone(tester);
    await haveClients(tester, phone.part);
    phone.service.offline = true;
    final id = await tester.routine('Mine to give', [entry('bodyweight-squat')]);
    await tester.core(
      () => store.saveWeek(
        week: Week(id: 0, name: 'My week', days: [id, null, null, null, null, null, null], active: false),
        todayDate: dateText(today()),
      ),
    );
    await tester.load(const ClientPage('1', 'Anu'));
    await tester.scrollUntilVisible(find.text('Give another plan'), 200);
    await tester.hit(find.text('Give another plan'));
    await tester.hit(find.text('My week'));
    expect(find.text('“My week 2” starts when Anu’s phone is next connected.'), findsOneWidget);
    expect(find.text('“My week” is kept in Anu’s plans. What Anu did stays.'), findsOneWidget);
  });

  testWidgets('two clients of one first name are asked about by their whole names', (tester) async {
    final phone = await coachingPhone(tester);
    await haveClients(tester, phone.part, extra: 2);
    phone.service.offline = true;
    await tester.load(const ClientPage('4', 'Client 0'));
    await tester.scrollUntilVisible(find.text('End coaching'), 200);
    await tester.hit(find.text('End coaching'));
    expect(find.text('End coaching with Client 0?'), findsOneWidget);
    expect(
      find.text(
        'You see nothing more of Client 0’s training, and your copy is deleted, on any other phone of yours '
        'when it is next connected. Client 0 keeps the plan.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('each of two asks is heard with its day', (tester) async {
    final handle = tester.ensureSemantics();
    final phone = await coachingPhone(tester);
    await haveClients(tester, phone.part);
    phone.service.offline = true;
    final (first, second) = await haveAsks(tester, phone.part);
    await tester.load(const ClientPage('1', 'Anu'));
    for (final day in [first, second]) {
      expect(find.bySemanticsLabel('Give $day back'), findsOneWidget);
      expect(find.bySemanticsLabel('Keep my change of $day'), findsOneWidget);
    }
    handle.dispose();
  });

  testWidgets('an ask about a change that has been changed again is not said to be seen', (tester) async {
    final phone = await coachingPhone(tester);
    await haveTrainer(tester, phone.part);
    phone.service.offline = true;
    await tester.load(const Scaffold(body: TodayPage()));
    await tester.hit(find.textContaining('Rahul changed'));
    await givePlan(tester, phone.part, 'Another', 'Something new');
    await tester.hit(find.text('Ask for the old one back'));
    expect(find.textContaining('will see that you asked'), findsNothing);
    expect(find.textContaining('nothing was asked'), findsOneWidget);
  });

  testWidgets('a new week is told to the service once, also with nothing else to say', (tester) async {
    final phone = await coachingPhone(tester);
    await haveTrainer(tester, phone.part);
    phone.service.answers['POST /v1/coach/sync'] = {
      'relation': '1',
      'seq': 2,
      'slots': <Object>[],
      'log': <Object>[],
      'lost': <Object>[],
      'weights': <Object>[],
    };
    int sent() => phone.service.requests.where((r) => r == 'POST /v1/coach/sync').length;
    await tester.core(() => phone.part.sync());
    expect(sent(), 1);
    await tester.core(() => phone.part.sync());
    expect(sent(), 1);
  });

  testWidgets('the consent names what is seen, and at the smallest screen Yes comes after it', (tester) async {
    final phone = await coachingPhone(tester, service: _accepting());
    await tester.load(const AcceptPage(code: code));
    expect(find.textContaining('Your name and profile,'), findsOneWidget);
    expect(find.text('Yes, be my trainer').hitTestable(), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    tester.view.physicalSize = const Size(320, 568);
    await tester.load(const AcceptPage(code: code), textScale: 2);
    tester.view.physicalSize = const Size(320, 568);
    await tester.answer();
    expect(find.text('Yes, be my trainer').hitTestable(), findsNothing);
    await tester.scrollUntilVisible(find.text('Yes, be my trainer'), 200, maxScrolls: 100);
    expect(find.text('Not now'), findsOneWidget);
    expect(phone.service.requests.where((r) => r.contains('accept')), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a code is said to work until a day and its month, also into the next year', (tester) async {
    final phone = await coachingPhone(tester);
    final until = DateTime(today().year + 1, 1, 6, 12).millisecondsSinceEpoch;
    final open = {'code': code, 'expires_at': until};
    phone.service.answers['GET /v1/coach/invites'] = {
      'items': [open],
    };
    phone.service.answers['POST /v1/coach/invites'] = open;
    phone.service.answers['GET /v1/coach'] = {'invites': <Object>[]};
    phone.service.answers['GET /v1/clients'] = {'items': <Object>[], 'next': null, 'active': 0};
    await tester.load(const ClientsPage());
    expect(find.text('Until 6 January'), findsOneWidget);
    await tester.hit(find.text('Invite someone'));
    expect(find.text('Read out this code, or send it. It works once, until 6 January.'), findsOneWidget);
  });

  test('a plan given beside one of the same name gets the next number, and stays within 80 letters', () {
    expect(secondName('Push'), 'Push 2');
    expect(secondName('Push 2'), 'Push 3');
    expect(secondName('Push 99'), 'Push 100');
    // A year or a distance is part of the name.
    expect(secondName('Winter 2026'), 'Winter 2026 2');
    expect(secondName('Push 100'), 'Push 100 2');
    expect(secondName('a' * 80), '${'a' * 78} 2');
    expect(secondName('a' * 79), '${'a' * 78} 2');
    expect(secondName('${'a' * 77} 99'), '${'a' * 76} 100');
    // Two letters that are one on the screen are kept together or left out together.
    expect(secondName('${'a' * 77}e\u0301'), '${'a' * 77} 2');
  });
}
