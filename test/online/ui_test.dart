import 'dart:async';

import 'package:fit_app/plans/wording.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' show Section;
import 'package:fit_app/main.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/edit_profile_page.dart';
import 'package:fit_app/online/people_page.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/face.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/person_page.dart';
import 'package:fit_app/online/profile_page.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/plans/find_page.dart';
import 'package:fit_app/plans/single_page.dart';
import 'package:fit_app/plans/share_page.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' as core;
import 'package:fit_app/you/you_tab.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/you/settings_page.dart';
import 'package:fit_app/online/account_rows.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../library_support.dart';
import '../support.dart';
import 'fake.dart';
import 'plans.dart';

const _author = 'b0000000000000000000000000000000';
const _plan = 'p0000000000000000000000000000000';

/// A service with one published plan by Asha.
FakeService _service({bool follows = false}) => FakeService()
  ..answers.addAll({
    'GET /v1/plans': {
      'items': [
        summary(uses: 1240, days: 2, week: [0, null, null, 0, null, null, null]),
      ],
      'next': null,
    },
    'GET /v1/plans/$_plan': detail(summary(uses: 1240)),
    'GET /v1/profiles/asha': {
      'id': _author,
      'handle': 'asha',
      'name': 'Asha Menon',
      'line': 'Personal trainer',
      'town': 'Kochi',
      'links': [
        {'url': 'https://www.instagram.com/asha.lifts'},
      ],
      'follows': follows,
    },
    'GET /v1/profiles/asha/plans': {
      'items': [summary(uses: 1240)],
      'next': null,
    },
    'GET /v1/me/plans': {'items': <Object>[], 'next': null},
  });

/// Records what Android would be asked to do.
List<MethodCall> _phone(WidgetTester tester) {
  final calls = <MethodCall>[];
  const channel = MethodChannel('online');
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
    calls.add(call);
    return null;
  });
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
  return calls;
}

/// The page's own list, not the chips or a text field.
Finder get _page => find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first;

extension on WidgetTester {
  /// Scrolls until [found] is built, waiting for the pages of a list on the way.
  Future<void> reach(Finder found) async {
    for (var i = 0; i < 30 && found.evaluate().isEmpty; i++) {
      await drag(_page, const Offset(0, -200));
      await answer();
    }
  }

  Future<void> tapText(String text) async {
    final found = find.text(text);
    await reach(found);
    await ensureVisible(found.first);
    await pump();
    await tap(found.first);
    await answer();
    await pump(const Duration(seconds: 1));
  }

  Future<void> see(String text) async {
    for (var i = 0; i < 20 && find.text(text).evaluate().isEmpty; i++) {
      await answer();
    }
    await reach(find.text(text));
    expect(find.text(text), findsWidgets);
  }
}

void main() {
  useRealStore();
  useFakeClips();
  setUp(() => plans = ShippedPlans());
  tearDown(() => online = null);

  testWidgets('built without the online part, nothing shows of it', (tester) async {
    final routine = await tester.routine('Push', [entry(bench)]);
    for (final page in [
      const FindPage(),
      const SinglePage(),
      const Material(child: YouTab()),
      SharePage(routineId: routine),
    ]) {
      await tester.load(page);
      for (final words in [
        'Search by name',
        'From other people',
        'Your profile',
        'Train with others',
        'Let everyone find it',
      ]) {
        expect(find.text(words), findsNothing);
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('other people\'s plans stand in one list with ours, after ours, and say nobody checked', (tester) async {
    online = fakeOnline(_service());
    await tester.load(const FindPage());
    await tester.see('From other people');
    await tester.see('Nobody has checked these.');
    await tester.see('Ten minutes of legs');
    expect(find.textContaining(RegExp(r'By Asha\. 1,240 people use it$')), findsOneWidget);
    expect(find.text('From people'), findsNothing);
  });

  testWidgets('with nothing published it says that nobody has shared one', (tester) async {
    final service = _service()..answers['GET /v1/plans'] = {'items': <Object>[], 'next': null};
    online = fakeOnline(service);
    await tester.load(const FindPage());
    await tester.see('Nobody has shared one yet.');
    expect(find.text('Nobody has checked these.'), findsNothing);
    await tester.drag(_page, const Offset(0, 3000));
    await tester.answer();
    await tester.tapText('Any days');
    await tester.tapText('3 days');
    await tester.see('Nobody has shared one like this yet.');
    service.offline = true;
    await tester.drag(_page, const Offset(0, 3000));
    await tester.answer();
    await tester.tapText('3 days');
    await tester.tapText('4 days');
    await tester.see('Published plans are not shown. You are not connected to the internet.');
    expect(find.textContaining('Nobody has shared'), findsNothing);
  });

  testWidgets('offline the shipped plans stay, with one quiet line', (tester) async {
    final service = _service()..offline = true;
    online = fakeOnline(service);
    await tester.load(const FindPage());
    await tester.see('Published plans are not shown. You are not connected to the internet.');
    service.offline = false;
    await tester.tapText('Try again');
    await tester.see('Ten minutes of legs');
  });

  testWidgets('searching asks the service for the words and keeps the shipped ones that fit', (tester) async {
    final service = _service();
    online = fakeOnline(service);
    await tester.load(const FindPage());
    await tester.enterText(find.byType(TextField), 'legs');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.answer();
    await tester.see('Ten minutes of legs');
    expect(service.asked.last.query['q'], 'legs');
  });

  testWidgets('being counted asks to sign in, with the birth date for a new account', (tester) async {
    final service = _service()..signsIn();
    var born = false;
    service.answers['POST /v1/sessions'] = (Asked a) {
      if (!(a.body! as Map).containsKey('born')) return FakeService.error(400, 'birth_date_needed');
      born = true;
      return {'token': 't', 'expires_at': 0, 'account_id': FakeService.myId};
    };
    service.answers['POST /v1/plans/$_plan/use'] = null;
    final google = FakeGoogle();
    online = fakeOnline(service, google: google);
    await tester.load(const FindPage());
    await tester.tapText('Ten minutes of legs');
    await tester.see('1,240 people use it');
    await tester.tapText('Count me as training with it');
    await tester.see('Continue with Google');
    expect(find.textContaining('Not your email.'), findsOneWidget);
    await tester.tapText('Continue with Google');
    await tester.see('When were you born?');
    await tester.tapText('Continue');
    await tester.see('Type the year, like 1990.');
    await tester.enterText(find.byType(TextField).last, '1956');
    await tester.tapText('Continue');
    expect(born, isTrue);
    expect(google.nonces, hasLength(1), reason: 'Google is not asked twice');
    // What was asked for is done once signed in.
    final use = service.asked.singleWhere((a) => a.path.endsWith('/use'));
    expect(use.body, {'consent': true});
    expect(await tester.core(() => store.counted(account: FakeService.myId, planId: _plan)), isTrue);
  });

  testWidgets('someone under 16 is told so', (tester) async {
    final service = _service()..signsIn();
    service.answers['POST /v1/sessions'] = FakeService.error(403, 'too_young');
    online = fakeOnline(service);
    await tester.load(const Scaffold(body: TrainWithOthers()));
    await tester.tapText('Train with others');
    await tester.tapText('Continue with Google');
    await tester.see('Brawno is for 16 and over.');
    expect(online!.signedIn, isFalse);
  });

  testWidgets('a person page shows links by their address, and following offline waits', (tester) async {
    final service = _service();
    online = await signedIn(service);
    final phone = _phone(tester);
    await tester.load(const PersonPage('asha'));
    await tester.see('Personal trainer');
    await tester.tapText('www.instagram.com/asha.lifts');
    expect(phone.single.arguments, {'url': 'https://www.instagram.com/asha.lifts'});
    service.offline = true;
    final button = find.text('Add friend');
    await tester.tapText('Add friend');
    await tester.see('Saved. It will be sent when you are connected.');
    service
      ..offline = false
      ..answers['PUT /v1/follows/$_author'] = null;
    await tester.runAsync(online!.flush);
    expect(service.requests.last, 'PUT /v1/follows/$_author');
    expect(button, findsNothing);
  });

  testWidgets('reporting and blocking', (tester) async {
    final service = _service()
      ..answers['POST /v1/reports'] = null
      ..answers['PUT /v1/blocks/$_author'] = null;
    online = await signedIn(service);
    await tester.load(const PersonPage('asha'));
    await tester.tap(find.byTooltip('More'));
    await tester.answer();
    await tester.tapText('Report');
    expect(
      find.descendant(of: find.byType(TextField), matching: find.text('What is wrong? (optional)')),
      findsNothing,
      reason: 'over the field, where it is not cut with large words',
    );
    expect(find.text('What is wrong? (optional)'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Selling pills');
    await tester.tapText('It is spam');
    expect(service.asked.last.body, {'about': 'profile', 'id': _author, 'reason': 'spam', 'note': 'Selling pills'});
    await tester.tap(find.byTooltip('More'));
    await tester.answer();
    await tester.tapText('Block Asha Menon');
    expect(service.requests, isNot(contains('PUT /v1/blocks/$_author')), reason: 'asked first');
    await tester.tapText('Block');
    expect(service.requests.last, 'PUT /v1/blocks/$_author');
  });

  testWidgets('publishing sends the week without notes or weights, and says what others see', (tester) async {
    final service = _service()..signsIn();
    final routine = await tester.routine('Push', [
      core.RoutineExercise(
        section: Section.workout,
        exerciseId: bench,
        notes: 'my bad shoulder',
        sets: [planned(grams: 42500, reps: 8)],
        alternatives: const [],
      ),
    ]);
    online = await signedIn(service);
    String? sent;
    final id = await tester.core(() => store.publishId(account: FakeService.myId, week: false, id: routine));
    service.answers['PUT /v1/plans/$id'] = (Asked a) {
      sent = '${a.body}';
      return null;
    };
    await tester.load(SharePage(routineId: routine));
    await tester.tapText('Where');
    await tester.tapText('Gym');
    await tester.tapText('Let everyone find it');
    await tester.see('Others will see');
    expect(find.textContaining('Your notes, weights and history are left out'), findsOneWidget);
    expect(find.textContaining('shoulder'), findsNothing);
    await tester.tapText('Update what others see');
    expect(sent, contains(bench));
    expect(sent, isNot(contains('shoulder')));
    expect(sent, isNot(contains('42500')));
    expect(sent, isNot(contains('42.5')));
  });

  testWidgets('deleting the account asks first and says what goes', (tester) async {
    final service = _service()
      ..signsIn()
      ..answers['DELETE /v1/me'] = null;
    online = await signedIn(service);
    await tester.load(const SettingsPage());
    await tester.tapText('Your account');
    await tester.tapText('Delete account');
    expect(find.textContaining('Your workouts stay on this one.'), findsOneWidget);
    expect(service.requests, isNot(contains('DELETE /v1/me')));
    await tester.tap(find.text('Delete'));
    await tester.answer();
    expect(service.requests, contains('DELETE /v1/me'));
    expect(online!.signedIn, isFalse);
  });

  testWidgets('under 18 there is no profile to edit and nothing to publish', (tester) async {
    final service = _service()..answers['GET /v1/me'] = FakeService.me(adult: false, name: '');
    online = await signedIn(service, adult: false);
    await tester.load(const ProfilePage());
    expect(find.textContaining('Profiles are for'), findsOneWidget);
    expect(find.text('Change'), findsNothing);
    expect(find.text('Save'), findsNothing);
    await tester.load(const SettingsPage());
    expect(find.text('What people see'), findsNothing);
  });

  testWidgets('a spent sign-in brings the Google button back and keeps the birth date', (tester) async {
    final service = _service()..signsIn();
    var tries = 0;
    service.answers['POST /v1/sessions'] = (Asked a) {
      final born = (a.body! as Map)['born'];
      return switch (++tries) {
        1 => FakeService.error(400, 'birth_date_needed'),
        // The nonce ran out while the form was filled in, or an answer was lost after it was used.
        2 => FakeService.error(401, 'bad_token'),
        _ =>
          born == null
              ? FakeService.error(400, 'birth_date_needed')
              : {'token': 't', 'expires_at': 0, 'account_id': FakeService.myId},
      };
    };
    final google = FakeGoogle();
    online = fakeOnline(service, google: google);
    await tester.load(const Scaffold(body: TrainWithOthers()));
    await tester.tapText('Train with others');
    await tester.tapText('Continue with Google');
    await tester.enterText(find.byType(TextField).last, '1956');
    await tester.tapText('Continue');
    await tester.see('Signing in with Google did not work. Try again.');
    await tester.tapText('Continue with Google');
    expect(google.nonces, hasLength(2));
    final sent = service.asked.lastWhere((a) => a.path == '/v1/sessions');
    expect((sent.body! as Map)['born'], {'year': 1956, 'month': 12});
    expect(online!.signedIn, isTrue);
  });

  Future<(int, String)> published(WidgetTester tester) async {
    final routine = await tester.routine('Push', [entry(bench)]);
    final id = await tester.core(() => store.publishId(account: FakeService.myId, week: false, id: routine));
    return (routine, id);
  }

  List<String> typed(WidgetTester tester) => [
    for (final field in tester.widgetList<TextField>(find.byType(TextField))) field.controller!.text,
  ];

  testWidgets('changing a published plan starts from what is published', (tester) async {
    final service = _service();
    online = await signedIn(service);
    final (routine, id) = await published(tester);
    service.answers['GET /v1/plans/$id'] = detail({
      ...summary(id: id, title: 'Push for beginners'),
      'about': 'For anyone new.',
      'place': 'dumbbells',
    });
    await tester.load(SharePage(routineId: routine));
    expect(typed(tester), ['Push for beginners', 'For anyone new.']);
    expect(tester.widget<ValueRow>(find.widgetWithText(ValueRow, 'Where')).value, placeName(core.Place.dumbbells));
  });

  testWidgets('a published plan that cannot be read is not overwritten with blanks', (tester) async {
    final service = _service();
    online = await signedIn(service);
    final (routine, _) = await published(tester);
    service.offline = true;
    await tester.load(SharePage(routineId: routine));
    expect(find.text('Let everyone find it'), findsNothing);
    expect(find.text('Connect to the internet to change what you published.'), findsOneWidget);
    expect(find.text('Send as a file'), findsOneWidget);
  });

  testWidgets('one still waiting to be sent is filled from the queue, offline too', (tester) async {
    final service = _service()..offline = true;
    online = await signedIn(service);
    final (routine, id) = await published(tester);
    final file = await tester.core(
      () => store.writePlan(
        plan: core.Plan(
          title: 'Queued title',
          about: 'Queued words',
          author: '',
          place: core.Place.dumbbells,
          days: 1,
          week: const [],
          routines: [
            core.Routine(id: 0, name: 'Push', exercises: [entry(bench)]),
          ],
        ),
      ),
    );
    await tester.core(() => online!.change('Publish', 'PUT', '/v1/plans/$id', body: file));
    await tester.load(SharePage(routineId: routine));
    expect(typed(tester), ['Queued title', 'Queued words']);
    expect(find.text('Let everyone find it'), findsOneWidget);
    online!.dispose();
  });

  testWidgets('signing in to publish what was published before goes back to check the words', (tester) async {
    final service = _service()..signsIn();
    online = fakeOnline(service);
    final (routine, id) = await published(tester);
    service.answers['GET /v1/plans/$id'] = detail(summary(id: id, title: 'Push for beginners'));
    await tester.load(SharePage(routineId: routine));
    await tester.tapText('Where');
    await tester.tapText('Gym');
    await tester.tapText('Let everyone find it');
    await tester.tapText('Publish');
    await tester.tapText('Continue with Google');
    await tester.see('You published this before. Check what it says now.');
    expect(typed(tester).first, 'Push for beginners');
    expect(service.requests.where((r) => r.startsWith('PUT')), isEmpty);
  });

  testWidgets('the share page is there at once, and what arrives late leaves alone what was typed', (tester) async {
    final service = _service();
    online = await signedIn(service);
    final (routine, id) = await published(tester);
    final hanging = Completer<Object?>();
    service.answers['GET /v1/plans/$id'] = hanging.future;
    await tester.load(SharePage(routineId: routine));
    expect(typed(tester), ['Push', '']);
    expect(find.text('Send as a file'), findsOneWidget);
    TextButton publish() => tester.widget(find.widgetWithText(TextButton, 'Let everyone find it'));
    expect(publish().onPressed, isNull, reason: 'what is published is not known yet');
    await tester.enterText(find.byType(TextField).last, 'My own words');
    await tester.tapText('Where');
    await tester.tapText('No equipment');
    hanging.complete(detail({...summary(id: id, title: 'Push for beginners'), 'place': 'dumbbells'}));
    await tester.answer();
    expect(typed(tester), ['Push for beginners', 'My own words']);
    expect(tester.widget<ValueRow>(find.widgetWithText(ValueRow, 'Where')).value, placeName(core.Place.none));
    expect(publish().onPressed, isNotNull);
  });

  testWidgets('a first publish removed before it was sent leaves nothing to connect for', (tester) async {
    final service = _service()..offline = true;
    online = await signedIn(service);
    final routine = await tester.routine('Push', [entry(bench)]);
    await tester.load(SharePage(routineId: routine));
    await tester.tapText('Where');
    await tester.tapText('Gym');
    await tester.tapText('Let everyone find it');
    await tester.tapText('Publish');
    final queued = await tester.core(() => store.outbox(account: FakeService.myId));
    await tester.core(() => online!.dismiss(queued.single));
    await tester.pumpWidget(const SizedBox());
    await tester.load(SharePage(routineId: routine));
    expect(find.text('Connect to the internet to change what you published.'), findsNothing);
    expect(find.text('Let everyone find it'), findsOneWidget);
    online!.dispose();
  });

  testWidgets('a session that ends on the count switch leaves it showing what will be sent', (tester) async {
    final service = _service()
      ..answers['GET /v1/plans'] = {
        'items': [
          summary(days: 2, week: [0, null, null, 0, null, null, null]),
        ],
        'next': null,
      }
      ..answers['POST /v1/plans/$_plan/use'] = FakeService.error(401, 'signed_out');
    online = await signedIn(service);
    await tester.load(const FindPage());
    await tester.tapText('Ten minutes of legs');
    await tester.tapText('Count me as training with it');
    expect(online!.signedIn, isFalse);
    expect(await tester.core(() => store.outbox(account: FakeService.myId)), hasLength(1));
    expect(await tester.core(() => store.counted(account: FakeService.myId, planId: _plan)), isTrue);
    expect(tester.widget<SwitchRow>(find.byType(SwitchRow)).value, isTrue);
  });

  testWidgets('the preview names the swap exercises, own ones too', (tester) async {
    online = await signedIn(_service());
    final own = await tester.core(
      () => store.createExercise(
        new_: const core.NewExercise(name: 'My cable press', kind: core.Kind.weightReps, muscle: 'Chest'),
      ),
    );
    final routine = await tester.routine('Push', [
      core.RoutineExercise(
        section: Section.workout,
        exerciseId: bench,
        notes: '',
        sets: [planned(reps: 8)],
        alternatives: ['barbell-squat', own.id],
      ),
    ]);
    await tester.load(SharePage(routineId: routine));
    await tester.tapText('Where');
    await tester.tapText('Gym');
    await tester.tapText('Let everyone find it');
    await tester.see('Others will see');
    expect(find.textContaining('Or Barbell squat, My cable press'), findsOneWidget);
  });

  testWidgets('a waiting change can be removed', (tester) async {
    final service = _service()..offline = true;
    online = await signedIn(service);
    await tester.core(() => online!.change('Follow Asha', 'PUT', '/v1/follows/$_author'));
    await tester.load(const AccountPage());
    await tester.tapText('Remove');
    expect(await tester.core(() => store.outbox(account: FakeService.myId)), isEmpty);
    online!.dispose();
  });

  testWidgets('signing out with changes not sent asks first', (tester) async {
    final service = _service()..offline = true;
    online = await signedIn(service);
    await tester.core(() => online!.change('Follow Asha', 'PUT', '/v1/follows/$_author'));
    await tester.load(const AccountPage());
    await tester.tapText('Sign out');
    expect(find.textContaining('One change has not been sent'), findsOneWidget);
    await tester.tapText('Stay signed in');
    expect(online!.signedIn, isTrue);
    expect(await tester.core(() => store.outbox(account: FakeService.myId)), hasLength(1));
    online!.dispose();
  });

  testWidgets('someone found to be under 18 when publishing publishes nothing', (tester) async {
    final service = _service()..answers['GET /v1/me'] = FakeService.me(adult: false);
    online = await signedIn(service);
    final routine = await tester.routine('Push', [entry(bench)]);
    await tester.load(SharePage(routineId: routine));
    await tester.tapText('Where');
    await tester.tapText('Gym');
    await tester.tapText('Let everyone find it');
    await tester.tapText('Publish');
    await tester.see('This needs you to be 18 or older.');
    expect(service.requests.where((r) => r.startsWith('PUT')), isEmpty);
  });

  testWidgets('publishing asks for a name and a handle first', (tester) async {
    for (final me in [FakeService.me(name: ''), FakeService.me(handle: null)]) {
      final service = _service()..answers['GET /v1/me'] = me;
      online = await signedIn(service);
      final routine = await tester.routine('Push', [entry(bench)]);
      await tester.load(SharePage(routineId: routine));
      await tester.tapText('Where');
      await tester.tapText('Gym');
      await tester.tapText('Let everyone find it');
      await tester.tapText('Publish');
      await tester.see('Others see your name and username with your plan.');
      expect(service.requests.where((r) => r.startsWith('PUT')), isEmpty);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('your own plan is never counted, also when signing in shows it is yours', (tester) async {
    final service = _service()
      ..signsIn()
      ..answers['GET /v1/plans'] = {
        'items': [
          summary(author: FakeService.myId, days: 2, week: [0, null, null, 0, null, null, null]),
        ],
        'next': null,
      };
    online = fakeOnline(service);
    await tester.load(const FindPage());
    await tester.tapText('Ten minutes of legs');
    await tester.tapText('Count me as training with it');
    await tester.tapText('Continue with Google');
    expect(online!.signedIn, isTrue);
    expect(service.requests.where((r) => r.endsWith('/use')), isEmpty);
  });

  testWidgets('a profile opened for one account is never saved onto another', (tester) async {
    final service = _service()
      ..signsIn()
      ..answers['DELETE /v1/sessions/current'] = null;
    online = await signedIn(service);
    await tester.load(const EditProfilePage(Profile(id: FakeService.myId, name: 'A')));
    service.answers['POST /v1/sessions'] = {'token': 'b', 'expires_at': 0, 'account_id': _author};
    await tester.core(() async {
      await online!.signOut();
      await online!.signIn('google-b');
    });
    await tester.tapText('Save');
    await tester.see('You are signed out. Sign in again.');
    expect(service.requests, isNot(contains('PUT /v1/me/profile')));
  });

  testWidgets('a picture is chosen on editing and goes with the profile, and only when there is one', (tester) async {
    final service = _service()
      ..signsIn()
      ..answers['PUT /v1/me/profile'] = null;
    online = await signedIn(service);
    Object? sent() => service.asked.lastWhere((a) => a.path == '/v1/me/profile').body;

    await tester.load(const EditProfilePage(Profile(id: FakeService.myId, name: 'Meera')));
    expect(tester.widget<FacePicture>(find.byType(FacePicture)).code, readyFace(FakeService.myId));
    await tester.tapText('Save');
    expect(sent(), isNot(contains('avatar')));

    await tester.pumpWidget(const SizedBox());
    await tester.load(const EditProfilePage(Profile(id: FakeService.myId, name: 'Meera')));
    await tester.tapText('Change face');
    await tester.tapText('Use this');
    final code = tester.widget<FacePicture>(find.byType(FacePicture)).code;
    await tester.tapText('Save');
    expect(sent(), containsPair('avatar', code));
  });

  testWidgets('a profile shows its avatar, and a ready face without one', (tester) async {
    final service = _service()..signsIn();
    final asha = service.answers['GET /v1/profiles/asha']! as Map<String, Object?>;
    online = await signedIn(service);
    await tester.load(const PersonPage('asha'));
    await tester.see('Asha Menon');
    expect(tester.widget<FacePicture>(find.byType(FacePicture)).code, readyFace(_author));
    service.answers['GET /v1/profiles/asha'] = {...asha, 'avatar': 'a1bfaaaaaaaaa'};
    await tester.pumpWidget(const SizedBox());
    await tester.load(const PersonPage('asha'));
    await tester.see('Asha Menon');
    expect(tester.widget<FacePicture>(find.byType(FacePicture)).code, 'a1bfaaaaaaaaa');
  });

  testWidgets('the list of people is asked again for another account', (tester) async {
    final service = _service()
      ..signsIn()
      ..answers['DELETE /v1/sessions/current'] = null
      ..answers['GET /v1/me/following'] = {
        'items': [
          {'id': 'x', 'handle': 'of_a', 'name': 'Of A'},
        ],
        'next': null,
      };
    online = await signedIn(service);
    await tester.load(const PeopleList(PeopleKind.following));
    await tester.see('@of_a');
    service.answers['GET /v1/me/following'] = {'items': <Object>[], 'next': null};
    service.answers['POST /v1/sessions'] = {'token': 'b', 'expires_at': 0, 'account_id': _author};
    await tester.core(() async {
      await online!.signOut();
      await online!.signIn('google-b');
    });
    await tester.answer();
    expect(find.text('@of_a'), findsNothing);
    await tester.see('You have not added anyone yet.');
  });

  testWidgets('the line that more people are coming follows the phone from dark to light', (tester) async {
    final more = Completer<Object?>();
    final service = _service()
      ..signsIn()
      ..answers['GET /v1/me/following'] = (Asked asked) => asked.query.containsKey('cursor')
          ? more.future
          : {
              'items': [
                {'id': 'x', 'handle': 'of_a', 'name': 'Of A'},
              ],
              'next': 'page2',
            };
    online = await signedIn(service);
    await tester.load(const PeopleList(PeopleKind.following));
    Color? color() => tester.renderObject<RenderParagraph>(find.text('Loading…')).text.style?.color;
    expect(color(), AppColors.dark.dim);
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light, home: const PeopleList(PeopleKind.following)));
    await tester.pump(const Duration(seconds: 1));
    expect(color(), AppColors.light.dim);
    // Answered, so that nothing is left waiting.
    more.complete({'items': <Object>[], 'next': null});
    await tester.answer();
  });

  testWidgets('what waited is sent when the app starts, and again on coming back', (tester) async {
    final service = _service()..offline = true;
    online = await signedIn(service);
    _phone(tester);
    Future<void> queue(String who) => tester.core(() => online!.change(who, 'PUT', '/v1/follows/$who'));
    await queue('x');
    service
      ..offline = false
      ..answers['PUT /v1/follows/x'] = null
      ..answers['PUT /v1/follows/y'] = null;
    await tester.load(const Shell());
    expect(service.requests, contains('PUT /v1/follows/x'));
    service.offline = true;
    await queue('y');
    service.offline = false;
    for (final state in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.answer();
    expect(service.requests, contains('PUT /v1/follows/y'));
    await tester.pumpWidget(const SizedBox());
    online!.dispose();
  });

  testWidgets('coming back again and again does not ask who one is each time', (tester) async {
    var clock = DateTime.now().millisecondsSinceEpoch;
    final before = live;
    live = LiveModel(now: () => clock);
    addTearDown(() => live = before);
    final service = _service()..signsIn();
    online = await signedIn(service);
    _phone(tester);
    await tester.load(const Shell());
    int asked() => service.requests.where((r) => r == 'GET /v1/me').length;
    Future<void> comeBack() async {
      for (final state in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.answer();
    }

    expect(asked(), 1);
    // Between sets, the phone goes in the pocket and comes out.
    for (var i = 0; i < 5; i++) {
      clock += const Duration(seconds: 50).inMilliseconds;
      await comeBack();
    }
    expect(asked(), 1);
    clock += const Duration(minutes: 1).inMilliseconds;
    await comeBack();
    expect(asked(), 2);
    await tester.pumpWidget(const SizedBox());
    online!.dispose();
  });

  testWidgets('only a plan id opens from a link, also while the app is running', (tester) async {
    final service = _service();
    online = await signedInOnce(service);
    final id = 'c' * 32;
    service.answers['GET /v1/plans/$id'] = detail(summary(id: id, title: 'Linked plan'));
    var link = '../me';
    const channel = MethodChannel('online');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => call.method == 'takeLink' ? link : null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.load(const Shell());
    for (final bad in [link, 'C' * 32, 'c' * 31]) {
      link = bad;
      await messenger.handlePlatformMessage(
        'online',
        const StandardMethodCodec().encodeMethodCall(const MethodCall('link')),
        (_) {},
      );
      await tester.answer();
    }
    expect(service.requests.where((r) => r.contains('/v1/plans/')), isEmpty);
    link = id;
    await messenger.handlePlatformMessage(
      'online',
      const StandardMethodCodec().encodeMethodCall(const MethodCall('link')),
      (_) {},
    );
    await tester.answer();
    await tester.see('Linked plan');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('every online screen fits 320 px and 200% text, in both themes, with labelled targets', (tester) async {
    final service = _service()..answers['GET /v1/me'] = FakeService.me();
    online = await signedIn(service);
    final routine = await tester.routine('Push', [entry(bench)]);
    final screens = <String, Widget>{
      'plans': const FindPage(),
      'person': const PersonPage('asha'),
      'profile': const ProfilePage(),
      'share': SharePage(routineId: routine),
    };
    final semantics = tester.ensureSemantics();
    for (final dark in [true, false]) {
      for (final MapEntry(:key, :value) in screens.entries) {
        await tester.load(value, textScale: 2, dark: dark);
        tester.view.physicalSize = const Size(320, 640);
        await tester.answer();
        expect(tester.takeException(), isNull, reason: key);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline), reason: key);
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline), reason: key);
        await tester.pumpWidget(const SizedBox());
      }
    }
    semantics.dispose();
  });
}
