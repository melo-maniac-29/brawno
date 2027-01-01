import 'dart:convert';

import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support.dart';
import 'fake.dart';

void main() {
  useRealStore();

  const me = FakeService.myId;
  Future<List<Outgoing>> waiting() => store.outbox(account: me);

  test('without both settings there is no online part', () {
    Online? made(String url, String client) => configuredOnline(url: url, clientId: client, debug: false);
    expect(configuredOnline(), isNull);
    expect(made('', 'client'), isNull);
    expect(made('https://service.test', ''), isNull);
    expect(made('http://service.test', 'client'), isNull);
    expect(made('https://service.test', 'client'), isNotNull);
  });

  test('signing in asks for a nonce, hands it to Google and keeps the session', () async {
    final service = FakeService()..signsIn(adult: false);
    final vault = FakeVault();
    final google = FakeGoogle();
    final online = fakeOnline(service, vault: vault, google: google);
    var changes = 0;
    online.addListener(() => changes++);
    final token = await online.askGoogle();
    expect(google.nonces, ['n1']);
    expect(token, 'google-token');
    await online.signIn(token!, born: (year: 2012, month: 3));
    expect(service.asked[1].body, {
      'id_token': 'google-token',
      'born': {'year': 2012, 'month': 3},
    });
    expect((online.accountId, online.adult, changes), (me, false, 1));
    expect(jsonDecode(vault.text!), {'token': 'session-token', 'account': me, 'adult': false});
    final again = fakeOnline(service, vault: vault);
    await again.load();
    expect((again.signedIn, again.adult), (true, false));
  });

  test('an unreadable session is thrown away, and never locks the phone out of its training', () async {
    final vault = FakeVault()..text = 'nonsense';
    final online = fakeOnline(FakeService(), vault: vault);
    await online.load();
    expect((online.signedIn, online.locked, vault.text), (false, false, '{"in":true}'));
  });

  test('a session the service no longer knows is forgotten, and reading still works', () async {
    final service = FakeService();
    service.answers['GET /v1/profiles/asha'] = (Asked a) => a.headers.containsKey('Authorization')
        ? FakeService.error(401, 'signed_out')
        : {'id': 'b', 'handle': 'asha', 'name': 'Asha', 'line': '', 'town': '', 'links': <Object>[]};
    final online = await signedIn(service);
    expect((await online.ask((api) => api.profile('asha'))).name, 'Asha');
    expect(online.signedIn, isFalse);
  });

  test('a change is sent at once, with its write id', () async {
    final service = FakeService()..answers['PUT /v1/follows/x'] = null;
    final online = await signedIn(service);
    expect(await online.change('Follow Asha', 'PUT', '/v1/follows/x'), Sent.now);
    expect(service.asked.single.headers['Write-Id'], hasLength(32));
    expect(await waiting(), isEmpty);
  });

  test('offline it waits, and is sent in order with the same ids when back', () async {
    final service = FakeService()
      ..offline = true
      ..answers['PUT /v1/follows/x'] = null
      ..answers['PUT /v1/follows/y'] = null;
    final online = await signedIn(service);
    expect(await online.change('Follow X', 'PUT', '/v1/follows/x'), Sent.later);
    expect(await online.change('Follow Y', 'PUT', '/v1/follows/y'), Sent.later);
    final ids = [for (final c in await waiting()) c.writeId];
    service.offline = false;
    await online.flush();
    expect(service.requests, ['PUT /v1/follows/x', 'PUT /v1/follows/y']);
    expect([for (final a in service.asked) a.headers['Write-Id']], ids);
    expect(await waiting(), isEmpty);
    online.dispose();
  });

  test('a used-up day and a server fault wait; a fault that stays is given up', () async {
    var code = 'daily_limit';
    final service = FakeService();
    service.answers['PUT /v1/follows/x'] = (Asked _) => FakeService.error(429, code);
    final online = await signedIn(service);
    expect(await online.change('Follow X', 'PUT', '/v1/follows/x'), Sent.later);
    for (var i = 0; i < 30; i++) {
      await online.flush();
    }
    expect((await waiting()).single.failed, isNull);
    code = 'internal';
    for (var i = 0; i < 30; i++) {
      await online.flush();
    }
    expect((await waiting()).single.failed, contains('our end'));
    final asked = service.asked.length;
    await online.flush();
    expect(service.asked, hasLength(asked), reason: 'given up is not sent again');
    online.dispose();
    await store.outboxClear();
  });

  test('a refusal is said at once, or kept with its reason when it comes later', () async {
    final service = FakeService()..answers['PUT /v1/follows/x'] = FakeService.error(403, 'adults_only');
    final online = await signedIn(service);
    await expectLater(
      online.change('Follow X', 'PUT', '/v1/follows/x'),
      throwsA(isA<Problem>().having((p) => p.code, 'code', 'adults_only')),
    );
    expect(await waiting(), isEmpty);
    service.offline = true;
    await online.change('Follow X', 'PUT', '/v1/follows/x');
    service.offline = false;
    await online.flush();
    final kept = (await waiting()).single;
    expect((kept.label, kept.failed), ('Follow X', 'This needs you to be 18 or older.'));
    await online.dismiss(kept);
    expect(await waiting(), isEmpty);
    online.dispose();
  });

  test('a refusal is told to whoever made the change, even when another round of sending did it', () async {
    final service = FakeService()
      ..answers['PUT /v1/follows/x'] = FakeService.error(403, 'adults_only')
      ..answers['PUT /v1/follows/y'] = FakeService.error(403, 'adults_only');
    final online = await signedIn(service);
    final refused = throwsA(isA<Problem>().having((p) => p.code, 'code', 'adults_only'));
    await Future.wait([
      expectLater(online.change('Follow X', 'PUT', '/v1/follows/x'), refused),
      expectLater(online.change('Follow Y', 'PUT', '/v1/follows/y'), refused),
    ]);
    expect(await waiting(), isEmpty);
  });

  test('one account never sends what another left', () async {
    await store.outboxAdd(
      change: const Outgoing(
        id: 0,
        writeId: '',
        account: 'someone-else',
        method: 'PUT',
        path: '/v1/follows/z',
        body: '',
        label: 'Z',
        attempts: 0,
      ),
    );
    final service = FakeService();
    final online = await signedIn(service);
    await online.flush();
    expect(service.asked, isEmpty);
    await store.outboxClear();
  });

  test('signing out forgets the session and empties the queue, also offline', () async {
    final service = FakeService()..offline = true;
    final vault = FakeVault()..text = jsonEncode({'token': 't', 'account': me, 'adult': true});
    final google = FakeGoogle();
    final online = fakeOnline(service, vault: vault, google: google);
    await online.load();
    await online.change('Follow X', 'PUT', '/v1/follows/x');
    await online.signOut();
    expect((online.signedIn, vault.text, google.forgotten), (false, '{"out":true}', 1));
    expect(await waiting(), isEmpty);
    online.dispose();
  });

  test('signing out everywhere and deleting need the service, and keep the session without it', () async {
    final service = FakeService()..offline = true;
    final online = await signedIn(service);
    for (final act in [online.signOutEverywhere, online.deleteAccount]) {
      await expectLater(act(), throwsA(isA<Problem>()));
      expect(online.signedIn, isTrue);
    }
    service.offline = false;
    service.answers['DELETE /v1/me'] = null;
    await online.deleteAccount();
    expect(service.requests, ['DELETE /v1/me']);
    expect(service.asked.single.headers.containsKey('Write-Id'), isFalse);
    expect(online.signedIn, isFalse);
  });
}
