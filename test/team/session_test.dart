import 'dart:async';
import 'dart:convert';

import 'package:fit_app/online/api.dart' show Problem;
import 'package:fit_app/online/online.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/team/session.dart';
import 'package:fit_app/team/wire.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:flutter_test/flutter_test.dart';

import '../live_support.dart';
import '../online/fake.dart';
import 'fake.dart';

const _id = '11111111111111111111111111111111';
const _other = 'b0000000000000000000000000000000';

late FakeService service;
late FakeSocket socket;
late FakeMemo memo;
late Online phone;
late TeamSession session;

Map<String, Object?> _info({bool host = true}) => {
  'id': _id,
  'host': host,
  if (host) 'code': 'ABCDEFGH',
  if (host) 'link': 'https://service.test/t/ABCDEFGH',
  'ends_at': clock + 6 * 3600 * 1000,
};

/// The plan the phone started the session with.
Map<String, Object?> get _plan => service.asked.firstWhere((a) => a.path == '/v1/teams').body! as Map<String, Object?>;

Map<String, Object?> _member(String id, String name, {int n = 0, Map<String, Object?> state = const {}}) => {
  'id': id,
  'name': name,
  'handle': null,
  'here': true,
  'n': n,
  'state': state,
};

Map<String, Object?> _welcome({int n = 0, Map<String, Object?> state = const {}, List<Object?> others = const []}) => {
  'type': 'welcome',
  'v': 1,
  'you': FakeService.myId,
  'host': FakeService.myId,
  'now': clock,
  'ends_at': clock + 6 * 3600 * 1000,
  'plan': _plan,
  'members': [_member(FakeService.myId, 'Me', n: n, state: state), ...others],
};

Future<void> _until(bool Function() done, [String what = '']) async {
  for (var i = 0; i < 400; i++) {
    if (done()) return;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  fail('Never happened $what');
}

/// Long enough for anything about to happen.
Future<void> _quiet() => Future<void>.delayed(const Duration(milliseconds: 80));

TeamSession _session() => TeamSession(
  phone,
  memo: memo,
  dial: socket.dial,
  wait: (_) => const Duration(milliseconds: 10),
  settle: const Duration(milliseconds: 2),
  newsFor: const Duration(milliseconds: 300),
);

/// A workout of the upper body, in a team workout this phone hosts, heard from.
Future<void> _start({List<Object?> others = const []}) async {
  await live.start(await upper());
  await session.start();
  await _until(() => socket.lines.isNotEmpty, 'a socket');
  socket.line.hear(_welcome(others: others));
  await _until(() => socket.line.updates.isNotEmpty, 'the first state');
}

Map<String, dynamic> get _state => socket.line.updates.last['state'] as Map<String, dynamic>;

Future<void> _next(Future<void> Function() change) async {
  final before = socket.line.updates.length;
  await change();
  await _until(() => socket.line.updates.length > before, 'a new state');
}

void main() {
  useLiveModel();

  setUp(() async {
    service = FakeService()
      ..answers.addAll({
        'POST /v1/teams': (Asked _) => _info(),
        'GET /v1/me/team': {'team': _info()},
        'DELETE /v1/teams/$_id/members/${FakeService.myId}': null,
      });
    socket = FakeSocket();
    memo = FakeMemo();
    phone = await signedIn(service);
    session = _session();
    await session.load();
    addTearDown(() => session.dispose());
  });

  test('without a team workout nothing is asked and nothing opened', () async {
    await live.start(await upper());
    await live.complete(live.benchSets.first.id);
    await live.finish(name: 'x', notes: '', endedMs: clock, updateRoutine: false);
    await _quiet();
    expect(service.asked, isEmpty);
    expect(socket.tries, 0);
  });

  test('it starts from the running workout, without weights, and says hello with the token in a header', () async {
    await _start();
    final routine = (_plan['routines'] as List).single as Map;
    expect(routine['name'], 'Upper');
    expect([for (final e in routine['exercises'] as List) (e as Map)['id']], [bench, pulldown]);
    // The workout itself has a weight to leave out.
    expect(live.workout!.exercises.expand((e) => e.sets).map((set) => set.values.weightGrams), contains(22500));
    expect(jsonEncode(_plan), isNot(contains('22500')));
    final line = socket.line;
    expect('${line.url}', 'wss://service.test/v1/teams/$_id/socket');
    expect(line.headers, {'Authorization': 'Bearer session-token'});
    expect(line.said.first, {'type': 'hello', 'v': 1});
    expect([_state['exercise'], _state['set'], _state['of'], _state['exercises']], [0, 0, 3, isEmpty]);
  });

  test('every done set is told, under a number that only grows', () async {
    await _start();
    final first = socket.line.updates.last['n'] as int;
    await _next(() => live.complete(live.benchSets.first.id));
    expect(socket.line.updates.last['n'], first + 1);
    expect(_state['exercises'], [
      {
        'slot': 0,
        'sets': [
          {'set': 0, 'weight_g': 22500, 'reps': 10},
        ],
      },
    ]);
    expect([_state['set'], _state['of'], _state['rest_until']], [1, 3, clock + 90000]);
    // Nothing new to say, nothing said.
    final said = socket.line.updates.length;
    session.inView = true;
    await _quiet();
    expect(socket.line.updates, hasLength(said));
  });

  test('a number already used by this phone before is counted past', () async {
    await live.start(await upper());
    await session.start();
    await _until(() => socket.lines.isNotEmpty);
    socket.line.hear(_welcome(n: 40, state: {'exercise': 0, 'set': 2}));
    await _until(() => socket.line.updates.isNotEmpty);
    expect(socket.line.updates.last['n'], 41);
  });

  test('hidden weights are never sent', () async {
    await _start();
    await _next(() => live.complete(live.benchSets.first.id));
    await _next(() async => session.hideWeights = true);
    expect(_state['hide_weights'], true);
    expect(jsonEncode(_state), isNot(contains('weight_g')));
    await _next(() => live.complete(live.benchSets[1].id));
    expect(jsonEncode(socket.line.updates.last), isNot(contains('22500')));
  });

  test('a swap, an exercise of one’s own and an extra one are told so that others can show them', () async {
    await _start();
    final own = await store.createExercise(
      new_: const NewExercise(name: 'Secret press', kind: Kind.weightReps, muscle: 'Chest'),
    );
    await _next(() => live.swap(live.workout!.exercises.first.id, own.id));
    expect(_state['doing'], 'other');
    await live.addExercises(['barbell-squat']);
    await _next(() async {
      final row = live.workout!.exercises.last;
      await live.setValues(row.sets.first.id, (v) => v.change(grams: 60000, reps: 5));
      await live.complete(row.sets.first.id);
    });
    expect(_state['exercises'], [
      {
        'slot': 2,
        'swapped': 'barbell-squat',
        'sets': [
          {'set': 0, 'weight_g': 60000, 'reps': 5},
        ],
      },
    ]);
    expect(jsonEncode(socket.line.updates), isNot(contains('Secret')));
  });

  test('an answer to starting that comes after it was given up on is answered by leaving', () async {
    session.dispose();
    session = TeamSession(phone, memo: memo, dial: socket.dial, giveUp: const Duration(milliseconds: 30));
    await session.load();
    final late = Completer<Object?>();
    service.answers['POST /v1/teams'] = (Asked _) => late.future;
    await live.start(await upper());
    await expectLater(session.start(), throwsA(isA<Problem>().having((p) => p.code, 'code', 'timeout')));
    expect(session.attached, isFalse);
    late.complete(_info());
    await _until(() => service.requests.contains('DELETE /v1/teams/$_id/members/${FakeService.myId}'), 'the leave');
    expect(session.attached, isFalse);
  });

  test('a late answer of the team that was got into on the second try is not left', () async {
    session.dispose();
    session = TeamSession(phone, memo: memo, dial: socket.dial, giveUp: const Duration(milliseconds: 30));
    await session.load();
    final late = Completer<Object?>();
    service.answers['POST /v1/teams'] = (Asked _) => late.future;
    await live.start(await upper());
    await expectLater(session.start(), throwsA(isA<Problem>()));
    service.answers['POST /v1/teams'] = (Asked _) => _info();
    await session.start();
    late.complete(_info());
    await _quiet();
    expect(service.requests.where((r) => r.startsWith('DELETE')), isEmpty);
    expect(session.attached, isTrue);
  });

  test('logging goes on while the service cannot be reached, and it is told later', () async {
    await _start();
    socket.down = true;
    service.offline = true;
    socket.line.drop();
    await _until(() => !session.connected);
    await live.complete(live.benchSets.first.id);
    expect(live.done, 1);
    await _until(() => socket.tries > 3, 'it keeps trying');
    socket.down = false;
    service.offline = false;
    await _until(() => socket.lines.length == 2);
    socket.line.hear(_welcome(n: 1, state: {'exercise': 0, 'set': 0, 'of': 3}));
    await _until(() => socket.line.updates.isNotEmpty);
    expect(((_state['exercises'] as List).single as Map)['sets'], hasLength(1));
  });

  test('what the service knows already is not sent again', () async {
    await _start();
    await _next(() => live.complete(live.benchSets.first.id));
    final last = socket.line.updates.last;
    socket.line.drop();
    await _until(() => socket.lines.length == 2);
    socket.line.hear(_welcome(n: last['n'] as int, state: last['state'] as Map<String, Object?>));
    await _quiet();
    expect(socket.line.updates, isEmpty);
  });

  test('waits longer between tries, up to a minute', () async {
    final waits = <int>[];
    final real = TeamSession(phone, memo: FakeMemo(), dial: socket.dial);
    addTearDown(real.dispose);
    for (var i = 0; i < 9; i++) {
      waits.add(real.backoff(i).inSeconds);
    }
    expect(waits, [1, 2, 4, 8, 16, 32, 60, 60, 60]);
  });

  test('another phone of the account takes over, and this one leaves it be until asked', () async {
    await _start();
    socket.line.drop(4000);
    await _until(() => session.elsewhere);
    await live.complete(live.benchSets.first.id);
    await _quiet();
    expect(socket.tries, 1);
    session.comeBack();
    await _until(() => socket.tries == 2);
  });

  for (final (name, sentence, happens) in <(String, String, void Function())>[
    ('the host ending it', youEnded, () => socket.line.hear({'type': 'ended'})),
    ('being removed', removed, () => socket.line.hear({'type': 'gone', 'id': FakeService.myId, 'why': 'removed'})),
    (
      'leaving on another phone',
      youLeft,
      () => socket.line.hear({'type': 'gone', 'id': FakeService.myId, 'why': 'left'}),
    ),
    ('no longer being in it', over, () => socket.line.drop(4001)),
    (
      'the time running out',
      timeUp,
      () {
        clock += 7 * 3600 * 1000;
        socket.line.hear({'type': 'ended'});
      },
    ),
  ]) {
    test('$name ends it in one sentence, and the workout goes on', () async {
      await _start();
      happens();
      await _until(() => session.notice != null);
      expect(session.notice, sentence);
      expect(session.attached, false);
      await live.complete(live.benchSets.first.id);
      await _quiet();
      expect(socket.tries, 1);
      expect(socket.line.closed, true);
      expect(live.done, 1);
    });
  }

  test('a reason from a newer service still ends it in words that are true', () async {
    await _start();
    socket.line.hear({'type': 'gone', 'id': FakeService.myId, 'why': 'something new'});
    await _until(() => session.notice != null);
    expect(session.notice, over);
  });

  test('a sign-in that has ended closes the socket', () async {
    await _start();
    service.answers['GET /v1/me/invites'] = FakeService.error(401, 'signed_out');
    await expectLater(session.invites(), throwsA(anything));
    expect([phone.signedIn, socket.line.closed, session.attached], [false, true, false]);
  });

  test('the time limit is kept by the phone itself, with no word from the service', () async {
    await live.start(await upper());
    await session.start();
    await _until(() => socket.lines.isNotEmpty);
    socket.line.hear(_welcome()..['ends_at'] = clock + 100);
    await _until(() => session.connected);
    clock += 200;
    await _until(() => session.notice != null);
    expect([session.notice, socket.line.closed], [timeUp, true]);
  });

  test('exercises done in another order are still told as the routine’s own', () async {
    await _start();
    final row = live.workout!.exercises.last;
    await live.move(row.id, -1);
    await _next(() => live.complete(row.sets.first.id));
    final done = (_state['exercises'] as List).single as Map;
    expect([done['slot'], done['swapped']], [1, null]);
  });

  test('nothing is said before the service has welcomed', () async {
    await live.start(await upper());
    await session.start();
    await _until(() => socket.lines.isNotEmpty, 'a socket');
    await live.complete(live.workout!.exercises.first.sets.first.id);
    await _quiet();
    expect(socket.line.updates, isEmpty);
    socket.line.hear(_welcome());
    await _until(() => socket.line.updates.isNotEmpty, 'the state');
  });

  test('someone whose phone sleeps between sets is not away for that', () async {
    await _start();
    const minute = 60000;
    Map<String, Object?> other({required int at, bool here = false, int? rest, bool finished = false}) => {
      ..._member(_other, 'Asha', n: 1, state: {'rest_until': rest, 'finished': finished}),
      'here': here,
      'at': at,
    };
    Future<bool> away(Map<String, Object?> member) async {
      socket.line.hear({'type': 'member', 'member': member});
      await _quiet();
      return session.away(session.others.single);
    }

    // Never seen leaving: the service says when they last said something.
    expect(await away(other(at: clock - 4 * minute)), false);
    expect(await away(other(at: clock - 6 * minute)), true);
    // Not while they rest, nor just after.
    expect(await away(other(at: clock - 6 * minute, rest: clock + minute)), false);
    expect(await away(other(at: clock - 6 * minute, rest: clock - minute ~/ 2)), false);
    expect(await away(other(at: clock - 9 * minute, rest: clock - 2 * minute)), true);
    // Done is done, and connected is there.
    expect(await away(other(at: clock - 60 * minute, finished: true)), false);
    expect(await away(other(at: clock - 60 * minute, here: true)), false);
    // Seen leaving just now, however long ago they last said something.
    expect(await away(other(at: clock - 60 * minute)), false);
    clock += 6 * minute;
    expect(session.away(session.others.single), true);
  });

  test('whoever has just finished a set is the news, for a short while', () async {
    await _start(others: [_member(_other, 'Asha', n: 1)]);
    Future<void> hear(int sets) async {
      socket.line.hear({
        'type': 'member',
        'member': _member(
          _other,
          'Asha',
          n: 2,
          state: {
            'exercises': [
              {
                'slot': 0,
                'sets': [
                  for (var s = 0; s < sets; s++) {'set': s},
                ],
              },
            ],
          },
        ),
      });
      await _quiet();
    }

    await hear(0);
    expect(session.news, null);
    await hear(1);
    expect(session.news, _other);
    await _until(() => session.news == null);
  });

  test('a session gone while away is found out from the service', () async {
    await _start();
    service.answers['GET /v1/me/team'] = {'team': null};
    socket.down = true;
    socket.line.drop();
    await _until(() => session.notice != null);
    expect(session.notice, over);
    final tries = socket.tries;
    await _quiet();
    expect(socket.tries, tries);
  });

  test('finishing says so, closes the socket and keeps nothing of the others', () async {
    await _start(others: [_member(_other, 'Asha')]);
    await _next(() => live.complete(live.benchSets.first.id));
    final line = socket.line;
    await live.finish(name: 'x', notes: '', endedMs: clock, updateRoutine: false);
    await _until(() => line.closed);
    final last = line.updates.last['state'] as Map;
    expect([last['finished'], last['rest_until']], [true, null]);
    expect((last['exercises'] as List), hasLength(1));
    await _quiet();
    expect(socket.tries, 1);
    expect(service.requests, isNot(contains('DELETE /v1/teams/$_id/members/${FakeService.myId}')));
    // The names are not kept on the phone.
    expect(memo.text, isNot(contains('Asha')));
    // The next one leaves the finished one first.
    await live.start(null);
    await live.addExercises([bench]);
    await session.start();
    final asked = service.requests;
    expect(
      asked.indexOf('DELETE /v1/teams/$_id/members/${FakeService.myId}'),
      inExclusiveRange(0, asked.lastIndexOf('POST /v1/teams')),
    );
  });

  test('discarding the workout leaves', () async {
    await _start();
    await live.discard();
    await _until(() => service.requests.contains('DELETE /v1/teams/$_id/members/${FakeService.myId}'));
    expect(socket.line.closed, true);
  });

  test('leaving works without the service', () async {
    await _start();
    service.offline = true;
    await session.leave();
    expect([session.attached, session.notice], [false, '$youLeft $othersLater']);
    expect(socket.line.closed, true);
    await live.complete(live.benchSets.first.id);
    expect(live.done, 1);
  });

  test('the app started again comes back into the session', () async {
    await _start();
    await _next(() async => session.hideWeights = true);
    session.dispose();
    socket = FakeSocket();
    live = newModel();
    await live.load();
    session = _session();
    await session.load();
    await _until(() => socket.lines.isNotEmpty);
    expect(session.attached, true);
    expect(session.hideWeights, true);
  });

  test('out of view there is no socket; back in view there is', () async {
    await _start();
    session.inView = false;
    expect(socket.line.closed, true);
    await live.complete(live.benchSets.first.id);
    await _quiet();
    expect(socket.tries, 1);
    session.inView = true;
    await _until(() => socket.lines.length == 2);
  });

  test('signing out closes it and forgets it', () async {
    await _start();
    await phone.signOut();
    await _quiet();
    expect([socket.line.closed, session.attached], [true, false]);
    expect((jsonDecode(memo.text!) as Map)['team'], null);
  });

  test('cheers show quietly, can be switched off, and reach who they are meant for', () async {
    await _start(others: [_member(_other, 'Asha')]);
    socket.line.hear({'type': 'cheer', 'from': _other, 'cheer': 'nice'});
    await _until(() => session.heard != null);
    expect([session.heard!.from, session.heard!.cheer], ['Asha', Cheer.nice]);
    session.cheer(Cheer.go, to: _other);
    expect(socket.line.said.last, {'type': 'cheer', 'n': clock, 'to': _other, 'cheer': 'go'});
    session.cheersOn = false;
    expect(session.heard, null);
    socket.line.hear({'type': 'cheer', 'from': _other, 'cheer': 'go'});
    await _quiet();
    expect(session.heard, null);
  });

  test('what others do is told by name, and what a newer version adds is passed over', () async {
    await _start(others: [_member(_other, 'Asha')]);
    socket.line.hear({'type': 'something new'});
    socket.line.hear({
      'type': 'member',
      'member': _member(_other, 'Asha', n: 3, state: {'exercise': 1, 'doing': 'barbell-squat', 'new field': 1}),
    });
    await _until(() => session.others.single.n == 3);
    expect(session.exerciseName(1, session.others.single.state.doing), 'Barbell squat');
    expect(session.exerciseName(0, null), 'Dumbbell bench press');
    expect(session.exerciseName(0, 'other'), 'Another exercise');
    socket.line.hear({'type': 'gone', 'id': _other, 'why': 'left'});
    await _until(() => session.others.isEmpty);
  });

  const leaving = 'DELETE /v1/teams/$_id/members/${FakeService.myId}';
  int left() => service.requests.where((r) => r == leaving).length;

  Future<void> offline() async {
    service.offline = true;
    socket.down = true;
  }

  void online() {
    service.offline = false;
    socket.down = false;
  }

  /// The app closed and started again, with what it remembers.
  Future<void> restart() async {
    session.dispose();
    live = newModel();
    await live.load();
    session = _session();
    await session.load();
  }

  test('leaving without a connection is told once there is one, and says so until then', () async {
    await _start();
    await offline();
    await session.leave();
    expect([session.attached, session.notice], [false, '$youLeft $othersLater']);
    online();
    await _until(() => left() == 1, 'the leave');
    await _until(() => session.notice == youLeft, 'the line to go');
    await _quiet();
    expect(left(), 1);
  });

  test('a leave still owed is remembered when the app closes', () async {
    await _start();
    await offline();
    await live.discard();
    await _until(() => session.unsent != null, 'owed');
    await restart();
    await _quiet();
    expect(left(), 0);
    online();
    await _until(() => left() == 1, 'the leave');
    await _until(() => ((jsonDecode(memo.text!) as Map)['owed'] as List).isEmpty, 'it to be forgotten');
  });

  test('after the session’s end nothing is owed any more', () async {
    await _start();
    await offline();
    await session.leave();
    clock += 7 * 3600 * 1000;
    online();
    await _quiet();
    expect([left(), session.unsent], [0, null]);
  });

  test('a leave is tried again when the app comes into view', () async {
    session.dispose();
    session = TeamSession(phone, memo: memo, dial: socket.dial, wait: (_) => const Duration(hours: 1));
    await session.load();
    await live.start(await upper());
    await session.start();
    await offline();
    await session.leave();
    session.inView = false;
    online();
    await _quiet();
    expect(left(), 0);
    session.inView = true;
    await _until(() => left() == 1, 'the leave');
  });

  test('finishing without a connection is told once there is one', () async {
    await _start();
    await _next(() => live.complete(live.benchSets.first.id));
    await offline();
    socket.line.drop();
    await _until(() => !session.connected);
    await live.complete(live.benchSets[1].id);
    await _quiet();
    await live.finish(name: 'x', notes: '', endedMs: clock, updateRoutine: false);
    expect(session.unsent, othersLater);
    await restart();
    online();
    await _until(() => socket.lines.length == 2, 'a socket for the last word');
    socket.line.hear(_welcome(n: 1, state: {'exercise': 0, 'set': 1, 'of': 3}));
    await _until(() => socket.line.closed, 'told and closed');
    final last = socket.line.updates.single;
    expect([last['n'], (last['state'] as Map)['finished']], [2, true]);
    // With the set done while cut off.
    expect((((last['state'] as Map)['exercises'] as List).single as Map)['sets'], hasLength(2));
    await _quiet();
    expect([socket.tries, session.unsent, left()], [isPositive, null, 0]);
  });

  test('what the socket never carried is said again', () async {
    await _start();
    await _next(() => live.complete(live.benchSets.first.id));
    final dead = socket.line..answers = false;
    await live.finish(name: 'x', notes: '', endedMs: clock, updateRoutine: false);
    await _quiet();
    expect(dead.closed, false);
    dead.drop();
    await _until(() => socket.lines.length == 2, 'another socket');
    socket.line.hear(_welcome(n: 1));
    await _until(() => socket.line.closed);
    expect((socket.line.updates.single['state'] as Map)['finished'], true);
  });

  test('the last word follows the hide setting of the moment', () async {
    session.dispose();
    session = TeamSession(phone, memo: memo, dial: socket.dial, settle: const Duration(seconds: 5));
    await session.load();
    await live.start(await upper());
    await session.start();
    await _until(() => socket.lines.isNotEmpty);
    socket.line.hear(
      _welcome(
        n: 3,
        state: {
          'exercises': [
            {
              'slot': 0,
              'sets': [
                {'set': 0, 'weight_g': 22500, 'reps': 10},
              ],
            },
          ],
        },
      ),
    );
    await _until(() => session.connected);
    await live.complete(live.benchSets.first.id);
    session.hideWeights = true;
    await live.finish(name: 'x', notes: '', endedMs: clock, updateRoutine: false);
    await _until(() => socket.line.closed);
    final last = socket.line.updates.single['state'] as Map;
    expect([last['finished'], last['hide_weights']], [true, true]);
    expect(jsonEncode(last), isNot(contains('weight_g')));
  });

  test('hiding without a connection says when the others see it', () async {
    await _start();
    await _next(() => live.complete(live.benchSets.first.id));
    final told = socket.line.updates.last;
    await offline();
    socket.line.drop();
    await _until(() => !session.connected);
    expect(session.unsent, null);
    session.hideWeights = true;
    expect(session.unsent, othersLater);
    online();
    await _until(() => socket.lines.length == 2);
    socket.line.hear(_welcome(n: told['n'] as int, state: told['state'] as Map<String, Object?>));
    await _until(() => socket.line.updates.isNotEmpty);
    expect(jsonEncode(_state), isNot(contains('weight_g')));
    expect(session.unsent, null);
  });

  test('signing out leaves the session first', () async {
    service.answers['DELETE /v1/sessions/current'] = null;
    await _start();
    await phone.signOut();
    final asked = service.requests;
    expect(asked.indexOf(leaving), inExclusiveRange(0, asked.indexOf('DELETE /v1/sessions/current')));
    expect((jsonDecode(memo.text!) as Map)['owed'], isEmpty);
  });

  test('signed out without a connection, the leave is told at the next sign-in', () async {
    service.signsIn();
    await _start();
    await offline();
    await phone.signOut();
    await _quiet();
    online();
    await _quiet();
    expect(left(), 0);
    await phone.signIn('google');
    await _until(() => left() == 1, 'the leave');
  });

  test('a leave owed by one account is not sent, nor forgotten, as another', () async {
    service.signsIn();
    await _start();
    await offline();
    await phone.signOut();
    online();
    service.answers['POST /v1/sessions'] = {'token': 'token-b', 'expires_at': 0, 'account_id': _other};
    await phone.signIn('google-b');
    // Looking someone's code up first settles what this account owes.
    await expectLater(session.look(code: 'ABCDEFGH'), throwsA(anything));
    await _quiet();
    expect([left(), session.unsent], [0, null]);
    expect((jsonDecode(memo.text!) as Map)['owed'], hasLength(1));
  });

  test('a session open on the other phone is not left by signing out here', () async {
    service.answers['DELETE /v1/sessions/current'] = null;
    await _start();
    socket.line.drop(4000);
    await _until(() => session.elsewhere);
    await phone.signOut();
    await _quiet();
    expect(left(), 0);
  });

  test('an attempt that has not settled is waited for, and closed if it comes too late', () async {
    final opening = <Completer<void>>[];
    session.dispose();
    session = TeamSession(
      phone,
      memo: memo,
      wait: (_) => const Duration(milliseconds: 10),
      dial: (url, headers) async {
        final line = await socket.dial(url, headers);
        opening.add(Completer<void>());
        await opening.last.future;
        return line;
      },
    );
    await session.load();
    await live.start(await upper());
    await session.start();
    await _until(() => socket.lines.length == 1);
    session.inView = false;
    session.inView = true;
    await _quiet();
    expect(socket.tries, 1);
    opening.first.complete();
    await _until(() => socket.lines.length == 2, 'the next attempt');
    expect(socket.lines.first.closed, true);
    opening.last.complete();
    await _quiet();
    expect([socket.tries, socket.line.closed, session.elsewhere], [2, false, false]);
  });

  test('nobody is away for having gone while this phone was not listening', () async {
    await _start(others: [_member(_other, 'Asha', n: 1)]);
    socket.line.drop();
    await _until(() => socket.lines.length == 2);
    socket.line.hear(
      _welcome(
        others: [
          {..._member(_other, 'Asha', n: 1), 'here': false, 'at': clock - 30 * 60000},
        ],
      ),
    );
    await _until(() => session.connected);
    expect(session.away(session.others.single), false);
    // And stays seen leaving then, over another reconnect.
    clock += 6 * 60000;
    socket.line.drop();
    await _until(() => socket.lines.length == 3);
    socket.line.hear(
      _welcome(
        others: [
          {..._member(_other, 'Asha', n: 1), 'here': false, 'at': clock - 36 * 60000},
        ],
      ),
    );
    await _until(() => session.connected);
    expect(session.away(session.others.single), true);
  });

  test('an answer nobody expected does not stop the reconnecting', () async {
    await _start();
    service.answers['GET /v1/me/team'] = {'team': 'what'};
    socket.down = true;
    socket.line.drop();
    await _until(() => socket.tries > 4, 'it keeps trying');
    expect(session.attached, true);
  });

  test('a welcome that cannot be read is asked for again', () async {
    await live.start(await upper());
    await session.start();
    await _until(() => socket.lines.isNotEmpty);
    socket.line.hear(_welcome()..['plan'] = 7);
    await _until(() => socket.lines.length == 2, 'another try');
    socket.line.hear(_welcome());
    await _until(() => session.connected);
  });

  test('one unreadable member or invitation does not hide the others', () async {
    await _start(others: ['nonsense', _member(_other, 'Asha')]);
    expect([for (final m in session.others) m.name], ['Asha']);
    service.answers['GET /v1/me/invites'] = {
      'items': [
        {'team': 5},
        {
          'team': _id,
          'from': {'id': _other, 'handle': null, 'name': 'Asha'},
          'ends_at': clock,
        },
      ],
      'next': null,
    };
    expect(await session.invites(), hasLength(1));
  });

  test('a workout finished while the team workout is starting leaves no empty one behind', () async {
    final answer = Completer<Object?>();
    service.answers['POST /v1/teams'] = answer.future;
    await live.start(await upper());
    final starting = session.start();
    await _until(() => service.requests.contains('POST /v1/teams'));
    await live.complete(live.benchSets.first.id);
    await live.finish(name: 'x', notes: '', endedMs: clock, updateRoutine: false);
    answer.complete(_info());
    await starting;
    expect([session.attached, left()], [false, 1]);
    expect(socket.tries, 0);
  });

  test('the others are told the planned reps, not those already done', () async {
    await live.start(await upper());
    final planned = live.benchSets.first.values.reps!;
    await live.setValues(live.benchSets.first.id, (v) => v.change(reps: 3));
    await live.complete(live.benchSets.first.id);
    await session.start();
    final sets = (((_plan['routines'] as List).single as Map)['exercises'] as List).first as Map;
    expect(jsonEncode(sets['sets']), isNot(contains('3,3')));
    expect(jsonEncode(sets['sets']), contains('$planned'));
  });

  /// A plan with an exercise of the host's own.
  Map<String, Object?> theirs() => {
    'format': 1,
    'title': 'Towels',
    'place': 'gym',
    'days': 1,
    'exercises': [
      {'id': 'own:0123456789abcdef0123456789abcdef', 'name': 'Towel press', 'kind': 'weight-reps', 'muscle': 'Chest'},
    ],
    'routines': [
      {
        'name': 'Towels',
        'exercises': [
          {
            'id': 'own:0123456789abcdef0123456789abcdef',
            'sets': [
              {
                'count': 1,
                'reps': [8, 8],
                'rest': 90,
              },
            ],
          },
        ],
      },
    ],
  };

  Future<String> notedAs() async =>
      (await store.readPlan(json: jsonEncode(theirs()))).routines.single.exercises.single.exerciseId;

  Future<bool> kept(String id) => store.exercise(id: id).then((_) => true, onError: (Object _) => false);

  Future<void> joinTheirs() async {
    service.answers
      ..['POST /v1/teams/look'] = {'id': _id, 'host': 'Asha', 'plan': theirs()}
      ..['POST /v1/teams/join'] = _info(host: false);
    await session.join(await session.look(code: 'ABCDEFGH'), code: 'ABCDEFGH');
    await _until(() => socket.lines.isNotEmpty, 'a socket');
    socket.line.hear({
      'type': 'welcome',
      'v': 1,
      'you': FakeService.myId,
      'host': _other,
      'now': clock,
      'ends_at': clock + 6 * 3600 * 1000,
      'plan': theirs(),
      'members': [_member(FakeService.myId, 'Me')],
    });
    await _until(() => session.connected);
  }

  test('joining with a workout running leaves none of the host’s exercises on the phone', () async {
    final id = await notedAs();
    await live.start(await upper());
    await joinTheirs();
    expect(await kept(id), false);
    expect(session.exerciseName(0, null), 'Towel press');
  });

  test('discarding a joined workout leaves none of them either', () async {
    await joinTheirs();
    final id = live.workout!.exercises.single.exercise.id;
    expect(await kept(id), true);
    await live.discard();
    for (var i = 0; i < 100 && await kept(id); i++) {
      await _quiet();
    }
    expect(await kept(id), false);
  });

  test('a join that fails leaves none of them', () async {
    service.answers
      ..['POST /v1/teams/look'] = {'id': _id, 'host': 'Asha', 'plan': theirs()}
      ..['POST /v1/teams/join'] = FakeService.error(404, 'not_found');
    final preview = await session.look(code: 'ABCDEFGH');
    final id = await notedAs();
    await expectLater(session.join(preview, code: 'ABCDEFGH'), throwsA(anything));
    expect(await kept(id), false);
  });

  test('discarding after the app was closed leaves none of them either', () async {
    await joinTheirs();
    final id = live.workout!.exercises.single.exercise.id;
    await restart();
    await live.discard();
    for (var i = 0; i < 100 && await kept(id); i++) {
      await _quiet();
    }
    expect(await kept(id), false);
  });
}
