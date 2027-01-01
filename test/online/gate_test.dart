// When the app asks for a sign-in before it is used, and what it counts.
import 'dart:convert';

import 'package:fit_app/online/api.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake.dart';
import '../support.dart';

void main() {
  useRealStore();

  test('a new phone is locked until it signs in once, also after a restart without internet', () async {
    final service = FakeService()..signsIn();
    final vault = FakeVault();
    final online = fakeOnline(service, vault: vault);
    await online.load();
    expect((online.locked, online.signedOut), (true, false));
    await online.signIn('t');
    expect(online.locked, isFalse);
    final again = fakeOnline(service..offline = true, vault: vault);
    await again.load();
    expect((again.signedIn, again.locked), (true, false));
  });

  test('a session the service ends never locks, also after a restart', () async {
    final service = FakeService();
    final online = await signedIn(service);
    service.answers['GET /v1/me'] = FakeService.error(401, 'signed_out');
    await expectLater(online.ask((api) => api.me()), throwsA(isA<Problem>()));
    expect((online.signedIn, online.locked), (false, false));
    final again = fakeOnline(service, vault: online.vault as FakeVault);
    await again.load();
    expect((again.signedIn, again.locked), (false, false));
  });

  for (final (name, path, leave) in [
    ('signing out', '/v1/sessions/current', (online) => online.signOut()),
    ('deleting the account', '/v1/me', (online) => online.deleteAccount()),
  ]) {
    test('$name locks again, and says so after a restart', () async {
      final service = FakeService()..answers['DELETE $path'] = (204, null);
      final online = await signedIn(service);
      await leave(online);
      expect((online.locked, online.signedOut), (true, true));
      final again = fakeOnline(service, vault: online.vault as FakeVault);
      await again.load();
      expect((again.locked, again.signedOut), (true, true));
    });
  }

  test('opening is said once a week, by the week in UTC', () async {
    final service = FakeService()..answers['POST /v1/me/opened'] = {'adult': true};
    var now = DateTime.utc(2027, 1, 1, 12);
    final vault = FakeVault()..text = jsonEncode({'token': 't', 'account': FakeService.myId, 'adult': true});
    final online = fakeOnline(service, vault: vault, now: () => now);
    await online.load();
    await online.countOpen();
    // Sunday ends the same week.
    now = DateTime.utc(2027, 1, 3, 23, 59);
    await online.countOpen();
    expect(service.requests, ['POST /v1/me/opened']);
    now = DateTime.utc(2027, 1, 4);
    await online.countOpen();
    expect(service.requests, hasLength(2));
    expect(service.asked.last.headers.keys, isNot(contains('Write-Id')));
    expect(service.asked.last.body, isNull);
  });

  test('opening without internet is said later, and a session that has ended does not lock', () async {
    final service = FakeService()..offline = true;
    final online = await signedIn(service);
    await online.countOpen();
    service.offline = false;
    service.answers['POST /v1/me/opened'] = FakeService.error(401, 'signed_out');
    await online.countOpen();
    expect((online.signedIn, online.locked), (false, false));
  });

  test('the answer to opening says who has turned 18', () async {
    final service = FakeService()..answers['POST /v1/me/opened'] = {'adult': true};
    final online = await signedIn(service, adult: false);
    await online.countOpen();
    expect(online.adult, isTrue);
  });
}
