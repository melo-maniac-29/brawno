/// What coaching does when the service ends the session, and whose data the phone keeps.
library;

import 'dart:convert';
import 'dart:io';

import 'package:fit_app/coach/coach.dart';
import 'package:fit_app/main.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/profile_page.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/week/week.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../library_support.dart';
import '../support.dart';
import '../online/fake.dart';
import 'setup.dart';

const other = 'c0000000000000000000000000000000';

void main() {
  useRealStore();

  /// The service ends the session, and [account] then signs in.
  Future<void> endedThenSignedIn(WidgetTester tester, String account) async {
    final phone = await coachingPhone(tester);
    await haveTrainer(tester, phone.part);
    await haveClients(tester, phone.part);
    phone.service.answers['GET /v1/coach'] = FakeService.error(401, 'signed_out');
    await tester.core(() => phone.part.sync(pull: true));
    expect(phone.part.online.signedIn, isFalse);
    phone.service
      ..signsIn()
      ..answers['POST /v1/sessions'] = {'token': 'next', 'expires_at': 0, 'account_id': account};
    await tester.core(() async {
      await phone.part.online.signIn('google-token');
      phone.service.offline = true;
      await phone.part.sync();
      await phone.part.load();
    });
  }

  testWidgets('another account signing in takes the clients and the trainer off the phone', (tester) async {
    await endedThenSignedIn(tester, other);
    expect(await tester.core(() => store.bookClients(account: me)), isEmpty);
    expect(await tester.core(() => store.coachMine(account: me)), isNull);
  });

  testWidgets('the same account signing in again keeps its trainer and asks for the clients', (tester) async {
    await endedThenSignedIn(tester, me);
    expect(await tester.core(() => store.bookClients(account: me)), isEmpty);
    expect(await tester.core(() => store.coachMine(account: me)), isNotNull);
  });

  /// The service ends the session of a trainer, with a change of a plan not sent if [unsent].
  Future<Coaching> ended(WidgetTester tester, {required bool unsent}) async {
    final phone = await coachingPhone(tester);
    await haveClients(tester, phone.part);
    await tester.core(() async {
      if (unsent) await store.bookSetDay(account: me, relation: '1', day: 6, today: dateText(today()));
      phone.service.answers['PUT /v1/clients/${'1'.padLeft(32, '0')}/plan'] = FakeService.error(401, 'signed_out');
      phone.service.answers['GET /v1/clients'] = FakeService.error(401, 'signed_out');
      await phone.part.sync(pull: true);
      await phone.part.load();
    });
    expect(phone.part.online.signedIn, isFalse);
    expect(await tester.core(() => store.bookClients(account: me)), isEmpty, reason: 'at once');
    return phone.part;
  }

  testWidgets('when the service ends the session, plan changes not sent are said to be lost, once', (tester) async {
    await ended(tester, unsent: true);
    await tester.load(const Shell());
    expect(find.text(lostWords), findsOneWidget);
    await tester.hit(find.text('Close'));
    expect(find.text(lostWords), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.load(const Shell());
    expect(find.text(lostWords), findsNothing);
  });

  testWidgets('with nothing left to send, nothing is said', (tester) async {
    await ended(tester, unsent: false);
    await tester.load(const Shell());
    expect(find.text(lostWords), findsNothing);
  });

  testWidgets('signing out leaves no file of the coaching week', (tester) async {
    final phone = await coachingPhone(tester);
    final week = File('${phone.folder}/coach/week')..writeAsStringSync('1 2026-12-28');
    await tester.core(phone.part.online.signOut);
    expect(week.existsSync(), isFalse);
  });

  testWidgets('a sync that fails does not stop the next one', (tester) async {
    final phone = await coachingPhone(tester);
    await haveTrainer(tester, phone.part);
    final broken = File('${phone.folder}/coach/inviting');
    await tester.core(() async {
      broken.writeAsBytesSync([0xff, 0xfe]);
      await expectLater(phone.part.sync(pull: true), throwsA(isA<FileSystemException>()));
      broken.deleteSync();
      phone.service.asked.clear();
      await phone.part.sync(pull: true);
    });
    expect(phone.service.requests, contains('GET /v1/coach'));
  });

  testWidgets('after signing in, the service is asked once who the trainer and the clients are', (tester) async {
    final phone = await coachingPhone(tester);
    phone.service
      ..signsIn()
      ..answers['GET /v1/coach'] = {
        'trainer': {
          'relation': '1',
          'person': {'id': other, 'name': 'Rahul'},
          'from_ms': 0,
          'sharing': {'history': false, 'weight': false, 'notes': false},
        },
        'invites': <Object>[],
      }
      ..answers['GET /v1/clients'] = {'items': <Object>[], 'next': null, 'active': 0}
      ..answers['GET /v1/coach/invites'] = <Object>[]
      // Where the new week is told.
      ..answers['POST /v1/coach/sync'] = {
        'relation': '1',
        'seq': 0,
        'slots': <Object>[],
        'log': <Object>[],
        'lost': <Object>[],
        'weights': <Object>[],
      };
    int times(String request) => phone.service.requests.where((r) => r == request).length;
    await tester.core(() async {
      await phone.part.online.signOut();
      // No connection at first: the question waits.
      await phone.part.online.signIn('google-token');
      phone.service.offline = true;
      await phone.part.sync();
      phone.service.offline = false;
      phone.service.asked.clear();
      await phone.part.sync();
    });
    expect(phone.part.mine?.name, 'Rahul');
    expect((times('GET /v1/coach'), times('GET /v1/clients')), (1, 1));
    phone.service.answers['GET /v1/coach'] = {'invites': <Object>[]};
    await tester.core(() async {
      await phone.part.online.signOut();
      await phone.part.online.signIn('google-token');
      await phone.part.sync();
      phone.service.asked.clear();
      await phone.part.sync(pull: true);
    });
    expect(phone.service.requests, isEmpty, reason: 'nothing for someone who has neither');
    phone.service.answers['GET /v1/coach/invites'] = [
      {'code': code, 'expires_at': 0},
    ];
    await tester.core(() async {
      await phone.part.online.signOut();
      await phone.part.online.signIn('google-token');
      await phone.part.sync();
    });
    expect(phone.part.isTrainer, isTrue, reason: 'someone is still invited');
  });

  testWidgets('an end that has not gone yet does not bring the trainer back', (tester) async {
    final phone = await coachingPhone(tester);
    await haveTrainer(tester, phone.part);
    phone.service
      ..answers['POST /v1/coach/end'] = FakeService.error(429, 'daily_limit')
      ..answers['GET /v1/coach'] = {
        'trainer': {
          'relation': '1',
          'person': {'id': other, 'name': 'Rahul'},
          'from_ms': 0,
          'sharing': {'history': false, 'weight': false, 'notes': false},
        },
        'invites': <Object>[],
      }
      ..answers['GET /v1/clients'] = {'items': <Object>[], 'next': null, 'active': 0}
      ..answers['GET /v1/coach/invites'] = <Object>[];
    await tester.core(() async {
      await phone.part.end();
      await phone.part.refresh();
    });
    expect((phone.part.mine, phone.part.ending), (null, true));
  });

  testWidgets('signing out erases a clients file that cannot be opened', (tester) async {
    final service = FakeService();
    await tester.core(() async {
      final online = await signedIn(service);
      final folder = await Directory.systemTemp.createTemp('coach_broken');
      final file = File('${folder.path}/coach/clients.db')..createSync(recursive: true);
      file.writeAsStringSync('not a database ' * 100);
      expect(await coachingIn(online, folder.path), isNull);
      expect(file.existsSync(), isTrue, reason: 'kept while signed in');
      await online.signOut();
      expect(file.existsSync(), isFalse);
      folder.deleteSync(recursive: true);
    });
  });

  testWidgets('after a day’s limit, syncing waits for the time the service says', (tester) async {
    final service = FakeService();
    final vault = FakeVault()..text = jsonEncode({'token': 'session-token', 'account': me, 'adult': true});
    final online = Online(
      Uri.parse('https://service.test'),
      google: FakeGoogle(),
      vault: vault,
      send: service.send,
      retryAfter: const Duration(milliseconds: 20),
    );
    final (part, folder) = await tester.core(() async {
      await online.load();
      final folder = await Directory.systemTemp.createTemp('coach_limit');
      return ((await coachingIn(online, folder.path))!, folder);
    });
    addTearDown(() {
      part.dispose();
      folder.deleteSync(recursive: true);
    });
    await haveTrainer(tester, part);
    final tomorrow = DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch;
    service.answers['POST /v1/coach/sync'] = FakeService.error(429, 'daily_limit', retryAt: tomorrow);
    await tester.core(() async {
      await store.coachAsk(key: 'week', ask: true, version: 2);
      await part.sync();
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    expect(service.requests.where((r) => r == 'POST /v1/coach/sync'), hasLength(1));
  });

  for (final way in ['Sign out', 'Sign out on all phones']) {
    testWidgets('$way first sends an end that waits, and says who still reads if it cannot', (tester) async {
      final phone = await coachingPhone(tester);
      await haveTrainer(tester, phone.part);
      await tester.core(() async {
        phone.service.offline = true;
        await phone.part.end();
      });
      const words =
          'Rahul can still see your training, because ending has not been sent. Connect to the internet first.';
      Future<void> signOut() async {
        await tester.load(const AccountPage());
        await tester.hit(find.text(way));
      }

      await signOut();
      expect(find.textContaining(words), findsOneWidget);
      expect(find.widgetWithText(PillButton, 'Stay signed in'), findsOneWidget);
      await tester.hit(find.text('Stay signed in'));
      expect((phone.part.online.signedIn, phone.part.ending), (true, true));

      phone.service
        ..offline = false
        ..answers['DELETE /v1/sessions'] = <String, Object>{}
        ..asked.clear();
      await tester.pumpWidget(const SizedBox());
      await signOut();
      expect(find.textContaining(words), findsNothing);
      await tester.hit(find.descendant(of: find.byType(BottomSheet), matching: find.text('Sign out')));
      expect(phone.service.requests.first, 'POST /v1/coach/end', reason: 'sent before the session ends');
      expect(phone.part.online.signedIn, isFalse);
    });
  }

  testWidgets('a limit’s time already past by this phone’s clock does not make syncing run on and on', (tester) async {
    final service = FakeService();
    final vault = FakeVault()..text = jsonEncode({'token': 'session-token', 'account': me, 'adult': true});
    final online = Online(
      Uri.parse('https://service.test'),
      google: FakeGoogle(),
      vault: vault,
      send: service.send,
      retryAfter: const Duration(minutes: 1),
    );
    final (part, folder) = await tester.core(() async {
      await online.load();
      final folder = await Directory.systemTemp.createTemp('coach_limit');
      return ((await coachingIn(online, folder.path))!, folder);
    });
    addTearDown(() {
      part.dispose();
      folder.deleteSync(recursive: true);
    });
    await haveTrainer(tester, part);
    final tomorrow = DateTime.now().subtract(const Duration(days: 1)).millisecondsSinceEpoch;
    service.answers['POST /v1/coach/sync'] = FakeService.error(429, 'daily_limit', retryAt: tomorrow);
    await tester.core(() async {
      await store.coachAsk(key: 'week', ask: true, version: 2);
      await part.sync();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      // Ends a loop, so that a failure is reported and not waited for.
      service.answers['POST /v1/coach/sync'] = FakeService.error(400, 'bad_request');
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    expect(service.requests.where((r) => r == 'POST /v1/coach/sync'), hasLength(1));
  });

  for (final way in ['Sign out', 'Sign out on all phones']) {
    testWidgets('$way first sends an end that waits, and says who still reads if it cannot', (tester) async {
      final phone = await coachingPhone(tester);
      await haveTrainer(tester, phone.part);
      await tester.core(() async {
        phone.service.offline = true;
        await phone.part.end();
      });
      const words =
          'Rahul can still see your training, because ending has not been sent. Connect to the internet first.';
      Future<void> signOut() async {
        await tester.load(const AccountPage());
        await tester.hit(find.text(way));
      }

      await signOut();
      expect(find.textContaining(words), findsOneWidget);
      expect(find.widgetWithText(PillButton, 'Stay signed in'), findsOneWidget);
      await tester.hit(find.text('Stay signed in'));
      expect((phone.part.online.signedIn, phone.part.ending), (true, true));

      phone.service
        ..offline = false
        ..answers['DELETE /v1/sessions'] = <String, Object>{}
        ..asked.clear();
      await tester.pumpWidget(const SizedBox());
      await signOut();
      expect(find.textContaining(words), findsNothing);
      await tester.hit(find.descendant(of: find.byType(BottomSheet), matching: find.text('Sign out')));
      expect(phone.service.requests.first, 'POST /v1/coach/end', reason: 'sent before the session ends');
      expect(phone.part.online.signedIn, isFalse);
    });
  }

  testWidgets('sharing less takes over from sharing more that still waits', (tester) async {
    final phone = await coachingPhone(tester);
    await haveTrainer(tester, phone.part);
    final bodies = <Object?>[];
    await tester.core(() async {
      await phone.part.share(history: false, weight: true, notes: false);
      phone.service.answers['PUT /v1/coach/sharing'] = FakeService.error(429, 'daily_limit', retryAt: 4102444800000);
      await phone.part.share(history: true, weight: true, notes: false);
      phone.service
        ..answers['PUT /v1/coach/sharing'] = null
        ..asked.clear();
      phone.service.offline = true;
      // Weight off, while history, which the service never got, stays on.
      await phone.part.share(history: true, weight: false, notes: false);
      for (final change in await phone.part.online.waiting()) {
        final body = jsonDecode(change.body) as Map;
        bodies.add((change.label, body['history'], body['weight']));
      }
    });
    expect(bodies, [(lessLabel, false, false), ('What your trainer sees', true, false)]);
    // The sync each share begins ends before the test does.
    await tester.core(phone.part.sync);
  });

  testWidgets('a trainer who ends it takes what waits for them off the queue', (tester) async {
    final phone = await coachingPhone(tester);
    await haveTrainer(tester, phone.part);
    await tester.core(() async {
      phone.service.answers['PUT /v1/coach/sharing'] = FakeService.error(429, 'daily_limit', retryAt: 4102444800000);
      await phone.part.share(history: true, weight: false, notes: false);
      phone.service
        ..answers['GET /v1/coach'] = {'invites': <Object>[]}
        ..answers['GET /v1/clients'] = {'items': <Object>[], 'next': null, 'active': 0}
        ..answers['GET /v1/coach/invites'] = {'items': <Object>[]};
      await phone.part.refresh();
    });
    expect(await tester.core(phone.part.online.waiting), isEmpty);
  });

  testWidgets('signing out says when a full service will take the end', (tester) async {
    final phone = await coachingPhone(tester);
    await haveTrainer(tester, phone.part);
    final later = DateTime.now().add(const Duration(hours: 3));
    phone.service.answers['POST /v1/coach/end'] = FakeService.error(
      429,
      'daily_limit',
      retryAt: later.millisecondsSinceEpoch,
    );
    await tester.core(phone.part.end);
    await tester.load(const AccountPage());
    await tester.hit(find.text('Sign out'));
    String two(int n) => '$n'.padLeft(2, '0');
    expect(
      find.textContaining(
        'Rahul can still see your training, because ending has not been sent. '
        'The service is full for today. It will be sent after ${two(later.hour)}:${two(later.minute)}.',
      ),
      findsOneWidget,
    );
    // The queue's timer goes with the change.
    phone.service.answers['POST /v1/coach/end'] = null;
    await tester.core(phone.part.online.flush);
  });

  testWidgets('blocking the trainer takes what waits for them off the queue', (tester) async {
    final phone = await coachingPhone(tester);
    await haveTrainer(tester, phone.part);
    final left = await tester.core(() async {
      phone.service.offline = true;
      await phone.part.share(history: true, weight: false, notes: false);
      await phone.part.online.change('Block Rahul', 'PUT', '/v1/blocks/${phone.part.mine!.trainerId}');
      await phone.part.sync();
      final left = await phone.part.online.waiting();
      // The queue's timer goes with the change.
      phone.service.offline = false;
      phone.service.answers['PUT /v1/blocks/${phone.part.mine!.trainerId}'] = null;
      await phone.part.online.flush();
      await phone.part.sync();
      return left;
    });
    expect(left.map((c) => c.label), ['Block Rahul']);
  });
}
