/// What coaching does when the service ends the session, and whose data the phone keeps.
library;

import 'dart:io';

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
}
