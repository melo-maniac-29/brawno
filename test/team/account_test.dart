/// Nothing begun for one account in a team workout may finish as another: every await can outlive
/// the sign-in.
library;

import 'dart:async';

import 'package:fit_app/online/online.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' show Routine;
import 'package:fit_app/team/session.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:flutter_test/flutter_test.dart';

import '../live_support.dart';
import '../online/fake.dart';
import 'fake.dart';
import 'rig.dart' show Rig, asha, teamId;

const _b = 'b9999999999999999999999999999999';

late FakeService service;
late FakeSocket socket;
late FakeMemo memo;
late Online phone;
late TeamSession session;
late Rig rig;

Future<void> _until(bool Function() done, [String what = '']) async {
  for (var i = 0; i < 400; i++) {
    if (done()) return;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  fail('Never happened $what');
}

Future<void> _quiet() => Future<void>.delayed(const Duration(milliseconds: 80));

/// Until [request] is waiting at the service.
Future<void> _asked(String request) => _until(() => service.requests.contains(request), request);

/// Signs out, and another account in, on the same phone.
Future<void> _switch() async {
  service.answers['DELETE /v1/sessions/current'] = null;
  await phone.signOut();
  service.answers['POST /v1/sessions'] = {'token': 'token-b', 'expires_at': 0, 'account_id': _b};
  await phone.signIn('google-b');
}

/// What was sent as the second account under /v1/teams or /v1/me/.
List<String> get _asB => [
  for (final a in service.asked)
    if (a.headers['Authorization'] == 'Bearer token-b' && (a.path.startsWith('/v1/teams') || a.path == '/v1/me/team'))
      '${a.method} ${a.path}',
];

/// Makes [request] hang, and gives what lets it answer.
Completer<Object?> _hang(String request) {
  final hanging = Completer<Object?>();
  service.answers[request] = hanging.future;
  return hanging;
}

Future<Object?> _outcome(Future<Object?> work) => work.then((v) => null, onError: (Object e) => e);

/// A workout that takes a while to start: [meanwhile] happens before it has.
class _SlowStart extends LiveModel {
  _SlowStart(this.meanwhile) : super(now: () => clock);
  final Future<void> Function() meanwhile;

  @override
  Future<bool> startUnsaved(Routine routine) async {
    final started = await super.startUnsaved(routine);
    await meanwhile();
    return started;
  }
}

void main() {
  useLiveModel();

  setUp(() async {
    rig = Rig();
    service = rig.service;
    socket = rig.socket;
    memo = rig.memo;
    phone = await signedIn(service);
    session = TeamSession(phone, memo: memo, dial: socket.dial, settle: const Duration(milliseconds: 2));
    await session.load();
    addTearDown(() => session.dispose());
  });

  Future<void> nothingKept() async {
    await _quiet();
    expect(_asB, isEmpty);
    expect(session.attached, false);
    expect(socket.lines.where((l) => !l.closed), isEmpty);
    expect(memo.text ?? '', isNot(contains(teamId)));
  }

  test('a start still under way when the account changes leads nowhere', () async {
    await live.start(await upper());
    final hanging = _hang('POST /v1/teams');
    final work = _outcome(session.start());
    await _asked('POST /v1/teams');
    await _switch();
    hanging.complete(rig.info());
    expect(await work, isNotNull);
    await nothingKept();
  });

  test('a join still under way when the account changes is not made again as the next', () async {
    await live.start(await upper());
    final preview = await session.look(code: 'K7MQ2XPA');
    final hanging = _hang('POST /v1/teams/join');
    final work = _outcome(session.join(preview, code: 'K7MQ2XPA'));
    await _asked('POST /v1/teams/join');
    await _switch();
    hanging.complete(rig.info());
    expect(await work, isNotNull);
    await nothingKept();
  });

  test('what one account looked at, another does not join', () async {
    await live.start(await upper());
    final preview = await session.look(code: 'K7MQ2XPA');
    await _switch();
    expect(await _outcome(session.join(preview, code: 'K7MQ2XPA')), isNotNull);
    await nothingKept();
  });

  test('for a sign-in that has ended nothing is sent at all', () async {
    final ended = phone.current!;
    await _switch();
    final sent = service.asked.length;
    expect(await _outcome(phone.act(ended, 'DELETE', '/v1/teams/$teamId')), isNotNull);
    expect(service.asked, hasLength(sent));
  });

  test('a switch while the joined workout is starting leaves the next account out of it', () async {
    session.dispose();
    final slow = _SlowStart(_switch);
    addTearDown(slow.dispose);
    await slow.load();
    session = TeamSession(phone, memo: memo, dial: socket.dial, workout: slow);
    final preview = await session.look(code: 'K7MQ2XPA');
    expect(await _outcome(session.join(preview, code: 'K7MQ2XPA')), isNotNull);
    expect(slow.workout, isNotNull);
    await nothingKept();
  });

  test('a join overtaken by signing out starts nothing', () async {
    final preview = await session.look(code: 'K7MQ2XPA');
    final hanging = _hang('POST /v1/teams/join');
    final work = _outcome(session.join(preview, code: 'K7MQ2XPA'));
    await _asked('POST /v1/teams/join');
    service.answers['DELETE /v1/sessions/current'] = null;
    await phone.signOut();
    hanging.complete(rig.info());
    expect(await work, isNotNull);
    expect(live.workout, null);
    await nothingKept();
  });

  Future<void> inTeam() async {
    await live.start(await upper());
    await session.start();
    await _until(() => socket.lines.isNotEmpty, 'a socket');
    socket.line.hear({
      'type': 'welcome',
      'v': 1,
      'you': FakeService.myId,
      'host': FakeService.myId,
      'now': clock,
      'ends_at': clock + 6 * 3600 * 1000,
      'plan': Rig.plan,
      'members': [rig.member(FakeService.myId, 'Me', n: 0), ...rig.others],
    });
    await _until(() => session.connected, 'welcomed');
  }

  test('switching accounts closes the socket, and nothing more is said or heard', () async {
    await inTeam();
    final line = socket.line;
    await _switch();
    expect(line.closed, true);
    final said = line.sent.length;
    await live.complete(live.workout!.exercises.first.sets.first.id);
    await _quiet();
    expect([line.sent.length, socket.lines.length, session.others.length, session.notice], [said, 1, 0, null]);
    await nothingKept();
  });

  test('a socket that opens after the account changed is closed at once', () async {
    final dialing = Completer<void>();
    session.dispose();
    session = TeamSession(
      phone,
      memo: memo,
      dial: (url, headers) async {
        final line = await socket.dial(url, headers);
        await dialing.future;
        return line;
      },
    );
    await live.start(await upper());
    await session.start();
    await _until(() => socket.lines.isNotEmpty, 'dialing');
    await _switch();
    dialing.complete();
    await _quiet();
    expect([socket.line.closed, socket.line.sent], [true, isEmpty]);
  });

  test('an invitation, the end and a removal under way are not sent again as the next account', () async {
    for (final (request, act) in [
      ('PUT /v1/teams/$teamId/invites/$asha', () => session.invite(asha)),
      ('DELETE /v1/teams/$teamId', () => session.end()),
      ('DELETE /v1/teams/$teamId/members/$asha', () => session.remove(asha)),
    ]) {
      await inTeam();
      final hanging = _hang(request);
      final work = _outcome(act());
      await _asked(request);
      await _switch();
      hanging.complete(null);
      expect(await work, isNotNull, reason: request);
      expect(_asB, isEmpty, reason: request);
      expect(session.notice, null, reason: request);
      await live.discard();
      service.answers[request] = null;
      service.answers['POST /v1/sessions'] = {
        'token': 'session-token',
        'expires_at': 0,
        'account_id': FakeService.myId,
      };
      await phone.signOut();
      await phone.signIn('google-a');
      service.asked.clear();
      socket.lines.clear();
    }
  });

  test('leaving the other one is not carried out for the next account', () async {
    final hanging = _hang('GET /v1/me/team');
    final work = _outcome(session.leaveCurrent());
    await _asked('GET /v1/me/team');
    await _switch();
    hanging.complete({'team': rig.info()});
    await work;
    expect(service.requests.where((r) => r.startsWith('DELETE /v1/teams')), isEmpty);
  });

  test('one account’s invitations and friends are not handed to the next', () async {
    for (final (request, read) in [
      ('GET /v1/me/invites', () => session.invites()),
      ('GET /v1/me/friends', () => session.friends()),
    ]) {
      final hanging = _hang(request);
      final work = _outcome(read());
      await _asked(request);
      await _switch();
      hanging.complete({'items': <Object>[], 'next': null});
      expect(await work, isNotNull, reason: request);
      expect(_asB, isEmpty, reason: request);
    }
  });

  test('who one trained with is not shown to the next account', () async {
    await inTeam();
    await live.complete(live.workout!.exercises.first.sets.first.id);
    await live.finish(name: 'Upper', notes: '', endedMs: clock, updateRoutine: false);
    await _until(() => session.company != null);
    await _switch();
    expect(session.company, null);
  });
}
