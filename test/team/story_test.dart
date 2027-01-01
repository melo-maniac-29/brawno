/// One team workout from start to end: the app's own session against the real service on this
/// computer, over real HTTP and web sockets. It needs the service built (`service/check` does both),
/// so it runs only when asked:
///
///     BRAWNO_STORY=1 flutter test test/team/story_test.dart
///
/// The app holds one running workout, so only the host's is in the core. The other three phones get
/// a workout of the same shape, ticked by hand.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/team/session.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:flutter_test/flutter_test.dart';

import '../live_support.dart';
import '../online/fake.dart';
import 'fake.dart';

class _Server {
  _Server._(this._process, this._lines, this.url);
  final Process _process;
  final StreamIterator<String> _lines;
  final Uri url;

  static Future<_Server> start() async {
    final process = await Process.start('node', ['service/test/serve.mjs']);
    unawaited(stderr.addStream(process.stderr));
    final lines = StreamIterator(process.stdout.transform(utf8.decoder).transform(const LineSplitter()));
    while (await lines.moveNext()) {
      if (!lines.current.startsWith('{')) continue;
      return _Server._(process, lines, Uri.parse((jsonDecode(lines.current) as Map)['url'] as String));
    }
    throw StateError('The service did not start');
  }

  Future<String> token(String sub, String nonce) async {
    _process.stdin.writeln('token $sub $nonce');
    await _lines.moveNext();
    return _lines.current;
  }

  Future<void> stop() async {
    await _process.stdin.close();
    await _process.exitCode.timeout(const Duration(seconds: 20), onTimeout: () => _process.kill() ? -1 : -1);
  }
}

class _Google extends FakeGoogle {
  _Google(this.server, this.sub);
  final _Server server;
  final String sub;

  @override
  Future<String?> idToken(String nonce) => server.token(sub, nonce);
}

/// An adult with a name, signed in.
Future<Online> _account(_Server server, String name) async {
  final phone = Online(
    server.url,
    google: _Google(server, '$name-${DateTime.now().microsecondsSinceEpoch}'),
    vault: FakeVault(),
  );
  final token = (await phone.askGoogle())!;
  await expectLater(phone.signIn(token), throwsA(isA<Problem>()));
  await phone.signIn(token, born: (year: 1990, month: 3));
  await phone.api.write(
    'PUT',
    '/v1/me/profile',
    writeId: '${name.codeUnits.first}'.padLeft(32, 'a'),
    body: {'name': name, 'handle': null, 'line': '', 'town': '', 'links': <Object>[]},
  );
  return phone;
}

/// [workout] with one more set done.
Workout _tick(Workout workout, int exercise, int set) => Workout(
  id: workout.id,
  name: workout.name,
  startedMs: workout.startedMs,
  notes: '',
  currentSet: workout.exercises[exercise].sets[set].id,
  exercises: [
    for (final (e, row) in workout.exercises.indexed)
      WorkoutExercise(
        section: Section.workout,
        skipped: false,
        askFeel: false,
        id: row.id,
        exercise: row.exercise,
        notes: '',
        alternatives: const [],
        sets: [
          for (final (s, each) in row.sets.indexed)
            WorkoutSet(
              id: each.id,
              setType: each.setType,
              values: each.values,
              restS: each.restS,
              records: const [],
              doneAtMs: e == exercise && s == set ? clock : each.doneAtMs,
            ),
        ],
      ),
  ],
);

class _Phone {
  _Phone(this.online, this.model, this.session);
  final Online online;
  final LiveModel model;
  final TeamSession session;

  void tick(int exercise, int set) {
    model
      ..workout = _tick(model.workout!, exercise, set)
      // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
      ..notifyListeners();
  }
}

Future<void> _until(bool Function() done, String what) async {
  for (var i = 0; i < 1000; i++) {
    if (done()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('Never happened: $what');
}

void main() {
  useLiveModel();
  final skip = Platform.environment['BRAWNO_STORY'] == null ? 'BRAWNO_STORY=1 runs it' : false;

  test(
    'four train, one drops out and returns, one hides weights, one is removed, the host ends it',
    () async {
      clock = DateTime.now().millisecondsSinceEpoch;
      final server = await _Server.start();
      addTearDown(server.stop);

      final host = TeamSession(await _account(server, 'Asha'), memo: FakeMemo());
      addTearDown(host.dispose);
      await host.load();
      await live.start(await upper());
      final shape = live.workout!;
      final rows = await store.runningRows();
      await host.start();
      await _until(() => host.connected, 'the host is in');
      await host.refresh();
      final code = host.info!.code!;

      Future<_Phone> guest(String name) async {
        final online = await _account(server, name);
        final model = newModel()..workout = shape;
        final session = TeamSession(online, memo: FakeMemo(), workout: model, rows: () async => rows);
        addTearDown(session.dispose);
        await session.load();
        final preview = await session.look(code: code.toLowerCase());
        expect(
          [preview.host, preview.routine.name, preview.routine.sets],
          [
            'Asha',
            'Upper',
            [3, 1],
          ],
        );
        await session.join(preview, code: code);
        await _until(() => session.connected, '$name is in');
        return _Phone(online, model, session);
      }

      final ravi = await guest('Ravi');
      final meera = await guest('Meera');
      final dev = await guest('Dev');
      await _until(() => host.others.length == 3, 'the host sees three');
      List<String> names(TeamSession s) => [for (final m in s.others) m.name]..sort();
      expect(names(host), ['Dev', 'Meera', 'Ravi']);
      expect(names(ravi.session), ['Asha', 'Dev', 'Meera']);

      // What one lifts, the others see.
      int sets(TeamSession by, String name) =>
          by.others.firstWhere((m) => m.name == name).state.exercises.fold(0, (n, e) => n + e.sets.length);
      await live.complete(live.benchSets[0].id);
      for (final phone in [ravi, meera, dev]) {
        await _until(() => sets(phone.session, 'Asha') == 1, 'the set arrives');
      }
      final asha = ravi.session.others.firstWhere((m) => m.name == 'Asha').state;
      expect([asha.exercises.single.sets.single.weightG, asha.of, asha.set], [22500, 3, 1]);
      expect(ravi.session.restLeft(asha), inInclusiveRange(80, 90));

      // Ravi puts the phone away, misses a set, and comes back to it.
      ravi.session.inView = false;
      await _until(() => !host.others.firstWhere((m) => m.name == 'Ravi').here, 'Ravi is away');
      await live.complete(live.benchSets[1].id);
      ravi.tick(0, 0);
      ravi.session.inView = true;
      await _until(() => ravi.session.connected && sets(ravi.session, 'Asha') == 2, 'Ravi catches up');
      await _until(() => sets(host, 'Ravi') == 1, 'and what Ravi did away is told');

      // Meera keeps the weights to herself.
      meera.session.hideWeights = true;
      meera.tick(0, 0);
      await _until(() => sets(host, 'Meera') == 1, 'Meera lifts');
      final hidden = host.others.firstWhere((m) => m.name == 'Meera').state;
      expect(hidden.hideWeights, true);
      expect([hidden.exercises.single.sets.single.weightG, hidden.exercises.single.sets.single.reps], [null, 10]);

      await host.remove(host.others.firstWhere((m) => m.name == 'Dev').id);
      await _until(() => dev.session.notice != null, 'Dev hears of it');
      expect([dev.session.notice, dev.session.attached], [removed, false]);
      expect(dev.model.workout, isNotNull);
      await _until(() => ravi.session.others.length == 2, 'Dev is gone for the others');
      await expectLater(dev.session.look(code: code), throwsA(isA<Problem>()));

      await host.end();
      for (final phone in [ravi, meera]) {
        await _until(() => phone.session.notice != null, 'the end arrives');
        expect([phone.session.notice, phone.session.attached], [hostEnded, false]);
        expect(phone.model.workout, isNotNull);
      }
      expect([host.notice, host.attached], [youEnded, false]);
      // The host's workout saves as always.
      expect(await live.finish(name: 'Upper', notes: '', endedMs: clock + 1, updateRoutine: false), true);
      expect(live.workout, null);
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
