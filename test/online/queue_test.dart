/// The queue of changes: when it is sent, when it stops, and what each answer undoes.
library;

import 'dart:async';

import 'package:fit_app/online/online.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support.dart';
import '../timers.dart';
import 'fake.dart';

const _me = FakeService.myId;
const _plan = 'c0000000000000000000000000000000';

Future<List<Outgoing>> _waiting() => store.outbox(account: _me);

/// A routine on this phone, and the id it is published under.
Future<(int, String)> _publishedRoutine() async {
  final routine = await store.keepRoutine(
    routine: const Routine(id: 0, name: 'Push', exercises: []),
  );
  return (routine, await store.publishId(account: _me, week: false, id: routine));
}

void main() {
  useRealStore();

  /// Queues with no internet, then brings it back.
  Future<Online> queued(FakeService service, List<(String, String)> changes) async {
    service.offline = true;
    final online = await signedIn(service);
    addTearDown(online.dispose);
    for (final (method, path) in changes) {
      await online.change('$method $path', method, path);
    }
    service.offline = false;
    return online;
  }

  test('sending stops at the first change that has to wait', () async {
    final service = FakeService()
      ..answers['PUT /v1/follows/x'] = FakeService.error(429, 'rate_limited')
      ..answers['PUT /v1/follows/y'] = null;
    final online = await queued(service, [('PUT', '/v1/follows/x'), ('PUT', '/v1/follows/y')]);
    await online.flush();
    expect(service.requests, ['PUT /v1/follows/x']);
    expect(await _waiting(), hasLength(2));
  });

  test('a session that ends mid-queue keeps what is left, for signing in again, also after a restart', () async {
    final service = FakeService()
      ..answers['PUT /v1/follows/x'] = FakeService.error(401, 'signed_out')
      ..answers['PUT /v1/follows/y'] = null;
    service.offline = true;
    final vault = FakeVault()..text = '{"token":"t","account":"$_me","adult":true}';
    var online = fakeOnline(service, vault: vault);
    await online.load();
    await online.change('Follow X', 'PUT', '/v1/follows/x');
    await online.change('Follow Y', 'PUT', '/v1/follows/y');
    service.offline = false;
    await online.flush();
    online.dispose();
    expect((online.signedIn, service.requests.length), (false, 1));
    online = fakeOnline(service, vault: vault);
    await online.load();
    expect(await _waiting(), hasLength(2));
    service.signsIn();
    service.answers['PUT /v1/follows/x'] = null;
    await online.signIn('google');
    await online.flush();
    expect(service.requests, containsAllInOrder(['PUT /v1/follows/x', 'PUT /v1/follows/y']));
    expect(await _waiting(), isEmpty);
  });

  test('changes restored on a phone without their session are dropped, never sent', () async {
    await store.outboxAdd(
      change: const Outgoing(
        id: 0,
        writeId: '',
        account: _me,
        method: 'DELETE',
        path: '/v1/plans/$_plan',
        body: '',
        label: 'Old',
        attempts: 0,
      ),
    );
    final service = FakeService()..signsIn();
    final online = fakeOnline(service);
    await online.load();
    expect(await _waiting(), isEmpty);
    await online.signIn('google');
    await online.flush();
    expect(service.requests, isNot(contains('DELETE /v1/plans/$_plan')));
  });

  test('deleting what is already gone is done', () async {
    final online = await queued(FakeService(), [('DELETE', '/v1/follows/x')]);
    await online.flush();
    expect(await _waiting(), isEmpty);
  });

  test('lists are asked again after a block', () async {
    final service = FakeService()..answers['PUT /v1/blocks/x'] = null;
    final online = await signedIn(service);
    final before = online.lists;
    await online.change('Block X', 'PUT', '/v1/blocks/x');
    expect(online.lists, before + 1);
  });

  test('a refused publish takes a new id next time', () async {
    final (routine, id) = await _publishedRoutine();
    final service = FakeService();
    final online = await queued(service, [('PUT', '/v1/plans/$id')]);
    await online.flush();
    expect((await _waiting()).single.failed, isNotNull);
    expect(await online.planId(account: _me, week: false, localId: routine), isNot(id));
  });

  test('a take-down takes its id with it, and one still waiting already means a new id', () async {
    final (routine, id) = await _publishedRoutine();
    final service = FakeService()..answers['DELETE /v1/plans/$id'] = null;
    final online = await queued(service, [('DELETE', '/v1/plans/$id')]);
    expect(await online.publishedAs(account: _me, week: false, localId: routine), isNull);
    final next = await online.planId(account: _me, week: false, localId: routine);
    expect(next, isNot(id));
    service.answers['PUT /v1/plans/$next'] = null;
    await online.change('Publish', 'PUT', '/v1/plans/$next');
    expect(service.requests, ['DELETE /v1/plans/$id', 'PUT /v1/plans/$next']);

    service.answers['DELETE /v1/plans/$next'] = null;
    await online.change('Take down', 'DELETE', '/v1/plans/$next');
    expect(await store.published(account: _me, week: false, id: routine), isNull);
  });

  test('a refused count is undone, and so is one removed before it is sent', () async {
    final service = FakeService()..answers['POST /v1/plans/$_plan/use'] = FakeService.error(404, 'not_found');
    service.offline = true;
    final online = await signedIn(service);
    addTearDown(online.dispose);
    Future<bool> counted() => store.counted(account: _me, planId: _plan);
    Future<void> count(bool wanted) async {
      await store.setCounted(account: _me, planId: _plan, counted: wanted);
      await online.change('Count', 'POST', '/v1/plans/$_plan/use', body: {'consent': wanted});
    }

    for (final wanted in [true, false]) {
      await count(wanted);
      await online.dismiss((await _waiting()).single);
      expect(await counted(), !wanted);
      expect(await _waiting(), isEmpty);
    }
    await count(true);
    service.offline = false;
    await online.flush();
    expect(await counted(), isFalse);
  });

  test('a change removed while another is being sent is not sent', () async {
    final hanging = Completer<Object?>();
    final service = FakeService()
      ..answers['PUT /v1/follows/x'] = hanging.future
      ..answers['PUT /v1/follows/y'] = null;
    final online = await queued(service, [('PUT', '/v1/follows/x'), ('PUT', '/v1/follows/y')]);
    final round = online.flush();
    while (service.asked.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await online.dismiss((await _waiting()).last);
    hanging.complete(null);
    await round;
    expect(service.requests, ['PUT /v1/follows/x']);
  });

  /// One change that has to wait, and the timer for trying again.
  Future<(Online, HeldTimer)> waiting(FakeService service) async {
    const retryAfter = Duration(minutes: 1);
    final timers = HeldTimers(from: retryAfter);
    final online = await timers.run(() async {
      final online = Online(
        Uri.parse('https://service.test'),
        google: FakeGoogle(),
        vault: FakeVault()..text = '{"token":"t","account":"$_me","adult":true}',
        send: service.send,
        retryAfter: retryAfter,
      );
      addTearDown(online.dispose);
      await online.load();
      await online.change('Follow X', 'PUT', '/v1/follows/x');
      return online;
    });
    expect(await _waiting(), hasLength(1));
    return (online, timers.single);
  }

  /// Rings [timer], and waits until what it sends has arrived and been dealt with.
  Future<void> ring(FakeService service, Online online, HeldTimer timer) async {
    final arrived = Completer<void>();
    service.answers['PUT /v1/follows/x'] = (Asked _) => arrived.complete();
    timer.ring();
    await arrived.future;
    await online.flush();
  }

  test('what waits is tried again after a while', () async {
    final service = FakeService()..offline = true;
    final (online, timer) = await waiting(service);
    expect(timer.duration, const Duration(minutes: 1));
    service.offline = false;
    await ring(service, online, timer);
    expect(await _waiting(), isEmpty);
  });

  test('nothing is asked again before a used-up day is over', () async {
    final before = DateTime.now();
    final reset = DateTime.fromMillisecondsSinceEpoch(before.millisecondsSinceEpoch + 5 * 3600 * 1000);
    final service = FakeService()
      ..answers['PUT /v1/follows/x'] = FakeService.error(429, 'daily_limit', retryAt: reset.millisecondsSinceEpoch);
    final (online, timer) = await waiting(service);
    expect(DateTime.now().add(timer.duration).isBefore(reset), isFalse);
    expect(before.add(timer.duration).isAfter(reset.add(const Duration(milliseconds: 1))), isFalse);
    // A timer drops the rest, and would ask that much too early.
    expect(timer.duration.inMicroseconds % 1000, 0);
    expect(service.asked, hasLength(1));
    await ring(service, online, timer);
    expect(service.asked, hasLength(2));
    expect(await _waiting(), isEmpty);
  });

  test('removing an unsent first publish forgets its id; removing a later change keeps it', () async {
    final routine = await store.keepRoutine(
      routine: const Routine(id: 0, name: 'Push', exercises: []),
    );
    final service = FakeService();
    final online = await signedIn(service);
    addTearDown(online.dispose);
    Future<String?> id() => store.published(account: _me, week: false, id: routine);
    Future<void> publish() => online.publish('Publish', '{}', account: _me, week: false, localId: routine);
    Future<void> remove() async => online.dismiss((await _waiting()).last);

    service.offline = true;
    await publish();
    await publish();
    final made = await id();
    await remove();
    expect(await id(), made, reason: 'the other one still publishes it');
    await remove();
    expect(await id(), isNull);

    service.offline = false;
    service.answers['PUT /v1/plans/x'] = null;
    await publish().then((_) {}, onError: (_) {});
    // The refusal above took its id; this time it is accepted.
    for (final change in await _waiting()) {
      await online.dismiss(change);
    }
    service.offline = true;
    await publish();
    final sent = (await id())!;
    service.offline = false;
    service.answers['PUT /v1/plans/$sent'] = null;
    await online.flush();
    expect(await _waiting(), isEmpty);
    service.offline = true;
    await publish();
    await remove();
    expect(await id(), sent);
  });

  test('signing out forgets the id of a publish it throws away', () async {
    final routine = await store.keepRoutine(
      routine: const Routine(id: 0, name: 'Push', exercises: []),
    );
    final online = await signedIn(FakeService()..offline = true);
    await online.publish('Publish', '{}', account: _me, week: false, localId: routine);
    await online.signOut();
    expect(await store.published(account: _me, week: false, id: routine), isNull);
    online.dispose();
  });

  test('why a change waits is said as it is', () async {
    final now = DateTime(2026, 12, 29, 20);
    final service = FakeService()..offline = true;
    final online = await signedIn(service);
    addTearDown(online.dispose);
    Future<String> said() async {
      expect(await online.change('Follow X', 'PUT', '/v1/follows/x'), Sent.later);
      return online.whyWaiting(now);
    }

    expect(await said(), 'It will be sent when you are connected.');
    service.offline = false;
    service.answers['PUT /v1/follows/x'] = FakeService.error(
      429,
      'daily_limit',
      retryAt: DateTime(2026, 12, 30, 5, 30).millisecondsSinceEpoch,
    );
    expect(await said(), "You have reached today's limit. Try again after 05:30 tomorrow. It will be sent then.");
    service.answers['PUT /v1/follows/x'] = FakeService.error(429, 'rate_limited');
    expect(await said(), 'Too many requests at once. It will be sent in a minute.');
    service.answers['PUT /v1/follows/x'] = FakeService.error(500, 'internal');
    expect(await said(), 'Something went wrong at our end. It will be tried again.');
    service.answers['PUT /v1/follows/x'] = null;
    await online.flush();
    expect(await _waiting(), isEmpty);
  });

  test('an end of coaching is never given up: until it arrives, the trainer can read', () async {
    final service = FakeService()..answers['POST /v1/coach/end'] = FakeService.error(500, 'internal');
    final online = await signedIn(service);
    addTearDown(online.dispose);
    expect(
      await online.change('End of coaching with Rahul', 'POST', '/v1/coach/end', body: {'relation': '1'}),
      Sent.later,
    );
    for (var i = 0; i < 25; i++) {
      await online.flush();
    }
    expect((await _waiting()).single.failed, isNull);
  });

  /// A phone where a change waits for the day's limit, with another behind it.
  Future<(Online, FakeService)> blocked() async {
    final service = FakeService();
    final online = await signedIn(service);
    addTearDown(online.dispose);
    for (final request in ['PUT /v1/follows/y', 'POST /v1/coach/end', 'PUT /v1/coach/sharing', 'PUT /v1/blocks/z']) {
      service.answers[request] = null;
    }
    service.answers['PUT /v1/follows/x'] = FakeService.error(429, 'daily_limit', retryAt: 4102444800000);
    await online.change('Follow X', 'PUT', '/v1/follows/x');
    await online.change('Follow Y', 'PUT', '/v1/follows/y');
    service.asked.clear();
    return (online, service);
  }

  Future<List<String>> paths() async => [for (final c in await _waiting()) '${c.method} ${c.path}'];

  test('what takes away goes before all that waits, and the rest keeps its order', () async {
    final (online, service) = await blocked();
    for (final (label, method, path) in [
      ('End of coaching with Rahul', 'POST', '/v1/coach/end'),
      (lessLabel, 'PUT', '/v1/coach/sharing'),
      ('Block Z', 'PUT', '/v1/blocks/z'),
    ]) {
      service.asked.clear();
      expect(await online.change(label, method, path, body: {'relation': '1'}), Sent.now, reason: label);
      expect(service.requests.first, '$method $path');
    }
    expect(await paths(), ['PUT /v1/follows/x', 'PUT /v1/follows/y']);
    service
      ..answers['PUT /v1/follows/x'] = null
      ..asked.clear();
    await online.flush();
    expect(service.requests, ['PUT /v1/follows/x', 'PUT /v1/follows/y']);
  });

  test('a block drops what waits to follow or unblock that person', () async {
    final (online, service) = await blocked();
    await online.change('Follow Z', 'PUT', '/v1/follows/z');
    await online.change('Unblock Z', 'DELETE', '/v1/blocks/z');
    await online.change('Block Z', 'PUT', '/v1/blocks/z');
    expect(await paths(), ['PUT /v1/follows/x', 'PUT /v1/follows/y']);
  });

  test('a change for a coaching that has ended is dropped, not sent or shown', () async {
    final (online, service) = await blocked();
    await online.change('What your trainer sees', 'PUT', '/v1/coach/sharing', body: {'relation': '1'});
    await online.change('End of coaching with Rahul', 'POST', '/v1/coach/end', body: {'relation': '1'});
    expect(await paths(), ['PUT /v1/follows/x', 'PUT /v1/follows/y']);
    service
      ..answers['PUT /v1/follows/x'] = null
      ..answers['PUT /v1/coach/sharing'] = FakeService.error(404, 'not_found');
    await online.change('What your trainer sees', 'PUT', '/v1/coach/sharing', body: {'relation': '1'});
    expect(await _waiting(), isEmpty, reason: 'ended by the other side');
  });

  test('sharing less and blocking are never given up', () async {
    for (final (label, path) in [(lessLabel, '/v1/coach/sharing'), ('Block Z', '/v1/blocks/z')]) {
      final service = FakeService()..answers['PUT $path'] = FakeService.error(500, 'internal');
      final online = await signedIn(service);
      expect(await online.change(label, 'PUT', path, body: {'relation': '1'}), Sent.later);
      for (var i = 0; i < 25; i++) {
        await online.flush();
      }
      expect((await _waiting()).single.failed, isNull, reason: label);
      await store.outboxClear();
      online.dispose();
    }
  });

  test('after five faults, an end that keeps failing lets others pass, but those of its coaching', () async {
    final service = FakeService()..answers['POST /v1/coach/end'] = FakeService.error(500, 'internal');
    for (final request in ['PUT /v1/follows/x', 'PUT /v1/coach/sharing']) {
      service.answers[request] = null;
    }
    final online = await signedIn(service);
    addTearDown(online.dispose);
    await online.change('End of coaching with Rahul', 'POST', '/v1/coach/end', body: {'relation': '1'});
    await online.change('Follow X', 'PUT', '/v1/follows/x');
    await online.change('What your trainer sees', 'PUT', '/v1/coach/sharing', body: {'relation': '1'});
    await online.flush();
    expect((await _waiting()).length, 3, reason: 'four faults: all still wait their turn');
    service.asked.clear();
    await online.flush();
    expect(service.requests, ['POST /v1/coach/end', 'PUT /v1/follows/x']);
    expect((await _waiting()).map((c) => c.path), ['/v1/coach/end', '/v1/coach/sharing']);
    // Another coaching is another matter, and the end is still tried, and goes when it can.
    await online.change('What your trainer sees', 'PUT', '/v1/coach/sharing', body: {'relation': '2'});
    expect((await _waiting()).map((c) => c.body), isNot(contains(contains('"2"'))));
    service
      ..answers['POST /v1/coach/end'] = null
      ..asked.clear();
    await online.flush();
    expect(service.requests.first, 'POST /v1/coach/end');
    expect(await _waiting(), isEmpty);
  });

  test('behind a block that keeps failing, what is about that person waits', () async {
    final service = FakeService()..answers['PUT /v1/blocks/z'] = FakeService.error(500, 'internal');
    for (final request in ['PUT /v1/follows/x', 'PUT /v1/follows/z', 'DELETE /v1/blocks/z']) {
      service.answers[request] = null;
    }
    final online = await signedIn(service);
    addTearDown(online.dispose);
    await online.change('Block Z', 'PUT', '/v1/blocks/z');
    await online.change('Unblock Z', 'DELETE', '/v1/blocks/z');
    await online.change('Follow Z', 'PUT', '/v1/follows/z');
    await online.change('Follow X', 'PUT', '/v1/follows/x');
    for (var i = 0; i < 5; i++) {
      await online.flush();
    }
    expect((await _waiting()).map((c) => c.label), ['Block Z', 'Unblock Z', 'Follow Z']);
  });
}
