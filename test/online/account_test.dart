/// Nothing begun for one account may finish as another: every await can outlive the session.
library;

import 'dart:async';
import 'dart:convert';

import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:flutter_test/flutter_test.dart';

import '../support.dart';
import 'fake.dart';

const _a = FakeService.myId;
const _b = 'b0000000000000000000000000000000';

/// Signs another account in on the same phone.
Future<void> _signInB(Online online, FakeService service) async {
  service.answers['POST /v1/sessions'] = {'token': 'token-b', 'expires_at': 0, 'account_id': _b};
  service.answers['GET /v1/me'] = FakeService.me();
  await online.signIn('google-b');
}

/// Until the service has been asked [count] times.
Future<void> _asked(FakeService service, int count) async {
  while (service.asked.length < count) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  useRealStore();

  test('after signing out during a hanging request, the next change never goes as the next account', () async {
    final hanging = Completer<Object?>();
    final service = FakeService()
      ..offline = true
      ..answers['PUT /v1/follows/x'] = hanging.future
      ..answers['PUT /v1/follows/y'] = null
      ..answers['DELETE /v1/sessions/current'] = null;
    final online = await signedIn(service);
    await online.change('Follow X', 'PUT', '/v1/follows/x');
    await online.change('Follow Y', 'PUT', '/v1/follows/y');
    service.offline = false;
    final round = online.flush();
    await _asked(service, 1);
    await online.signOut();
    await _signInB(online, service);
    hanging.complete(null);
    await round;
    expect(service.requests, isNot(contains('PUT /v1/follows/y')));
    expect(online.accountId, _b);
  });

  test('a round stops once its session is over, and keeps the rest for signing in again', () async {
    final hanging = Completer<Object?>();
    final service = FakeService()
      ..offline = true
      ..answers['PUT /v1/follows/x'] = hanging.future
      ..answers['PUT /v1/follows/y'] = null
      ..answers['GET /v1/profiles/z'] = FakeService.error(401, 'signed_out');
    final online = await signedIn(service);
    await online.change('Follow X', 'PUT', '/v1/follows/x');
    await online.change('Follow Y', 'PUT', '/v1/follows/y');
    service.offline = false;
    final round = online.flush();
    await _asked(service, 1);
    await online.ask((api) => api.profile('z')).then((_) {}, onError: (_) {});
    hanging.complete(null);
    await round;
    expect(service.requests, isNot(contains('PUT /v1/follows/y')));
    expect((await store.outbox(account: _a)).map((c) => c.label), ['Follow Y']);
    online.dispose();
  });

  test('a late "signed out" for the last account leaves the next one signed in', () async {
    final hanging = Completer<Object?>();
    final service = FakeService()
      ..answers['PUT /v1/follows/x'] = hanging.future
      ..answers['DELETE /v1/sessions/current'] = null;
    final online = await signedIn(service);
    final change = online.change('Follow X', 'PUT', '/v1/follows/x').then((_) {}, onError: (_) {});
    await _asked(service, 1);
    await online.signOut();
    await _signInB(online, service);
    hanging.complete(FakeService.error(401, 'signed_out'));
    await change;
    expect(online.accountId, _b);
  });

  test('a read overtaken by another account is asked again as that one', () async {
    for (final late in [FakeService.error(401, 'signed_out'), FakeService.me(name: 'A')]) {
      final hanging = Completer<Object?>();
      final service = FakeService()..answers['DELETE /v1/sessions/current'] = null;
      final online = await signedIn(service);
      service.answers['GET /v1/me'] = hanging.future;
      final read = online.ask((api) => api.me());
      await _asked(service, 1);
      await online.signOut();
      await _signInB(online, service);
      service.answers['GET /v1/me'] = FakeService.me(name: 'B');
      hanging.complete(late);
      expect((await read).profile.name, 'B');
      expect(service.asked.last.headers['Authorization'], 'Bearer token-b');
      expect(online.accountId, _b);
    }
  });

  test('signing out or deleting that is answered late does not take the next account with it', () async {
    for (final (name, path) in [('out', 'DELETE /v1/sessions/current'), ('delete', 'DELETE /v1/me')]) {
      final hanging = Completer<Object?>();
      final service = FakeService()
        ..answers[path] = hanging.future
        ..answers['GET /v1/profiles/x'] = (Asked a) =>
            a.headers['Authorization'] == 'Bearer session-token' ? FakeService.error(401, 'signed_out') : null;
      final online = await signedIn(service);
      final leaving = name == 'out' ? online.signOut() : online.deleteAccount();
      await _asked(service, 1);
      // Its session ends meanwhile, and someone else signs in.
      await online.ask((api) => api.profile('x')).then((_) {}, onError: (_) {});
      await _signInB(online, service);
      hanging.complete(null);
      await leaving;
      expect(online.accountId, _b, reason: name);
    }
  });

  test('a session the service ended is forgotten by the account actions too', () async {
    final service = FakeService()..answers['DELETE /v1/sessions'] = FakeService.error(401, 'signed_out');
    final online = await signedIn(service);
    await expectLater(online.signOutEverywhere(), throwsA(isA<Problem>()));
    expect(online.signedIn, isFalse);
  });

  test('a change meant for one account is not queued for another', () async {
    final service = FakeService()..answers['DELETE /v1/sessions/current'] = null;
    final online = await signedIn(service);
    await online.signOut();
    await _signInB(online, service);
    await expectLater(
      online.change('Change your profile', 'PUT', '/v1/me/profile', body: <String, Object>{}, account: _a),
      throwsA(isA<Problem>().having((p) => p.code, 'code', 'signed_out')),
    );
    expect(await store.outbox(account: _b), isEmpty);
  });

  test('while signing in, nothing else is asked with the new token', () async {
    final hanging = Completer<Object?>();
    final service = FakeService()
      ..answers['POST /v1/sessions'] = {'token': 'token-b', 'expires_at': 0, 'account_id': _b}
      ..answers['GET /v1/me'] = hanging.future
      ..answers['GET /v1/profiles/x'] = null;
    final vault = FakeVault();
    final online = fakeOnline(service, vault: vault);
    final signing = online.signIn('google-b');
    await _asked(service, 2);
    await online.ask((api) => api.profile('x')).then((_) {}, onError: (_) {});
    expect(service.asked.last.headers.containsKey('Authorization'), isFalse);
    hanging.complete(FakeService.me());
    await signing;
    expect((jsonDecode(vault.text!) as Map)['token'], 'token-b');
  });
}
