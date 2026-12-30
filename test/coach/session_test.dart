/// What coaching does when the service ends the session, and whose data the phone keeps.
library;

import 'dart:io';

import 'package:fit_app/coach/coach.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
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

  testWidgets('the same account signing in again finds them', (tester) async {
    await endedThenSignedIn(tester, me);
    expect(await tester.core(() => store.bookClients(account: me)), hasLength(3));
    expect(await tester.core(() => store.coachMine(account: me)), isNotNull);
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
        'kept': <Object>[],
      }
      ..answers['GET /v1/clients'] = {'items': <Object>[], 'next': null, 'kept': <Object>[], 'active': 0}
      ..answers['GET /v1/coach/invites'] = {'items': <Object>[]};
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
    phone.service.answers['GET /v1/coach'] = {'invites': <Object>[], 'kept': <Object>[]};
    await tester.core(() async {
      await phone.part.online.signOut();
      await phone.part.online.signIn('google-token');
      await phone.part.sync();
      phone.service.asked.clear();
      await phone.part.sync(pull: true);
    });
    expect(phone.service.requests, isEmpty, reason: 'nothing for someone who has neither');
    phone.service.answers['GET /v1/coach/invites'] = {
      'items': [
        {'code': code, 'expires_at': 0},
      ],
    };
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
        'kept': <Object>[],
      }
      ..answers['GET /v1/clients'] = {'items': <Object>[], 'next': null, 'kept': <Object>[], 'active': 0}
      ..answers['GET /v1/coach/invites'] = {'items': <Object>[]};
    await tester.core(() async {
      await phone.part.end(keep: false);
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
}
