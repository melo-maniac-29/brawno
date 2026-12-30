/// The app's own client against the real service on this computer, through one whole story. It
/// needs the service built (`service/check` does both), so it runs only when asked:
///
///     BRAWNO_STORY=1 flutter test test/online/story_test.dart
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/publish_page.dart';
import 'package:fit_app/online/published.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support.dart';
import 'fake.dart';

class _Server {
  _Server._(this._process, this._lines, this.url, this.data);
  final Process _process;
  final StreamIterator<String> _lines;
  final Uri url;
  final String data;

  static Future<_Server> start() async {
    final process = await Process.start('node', ['service/test/serve.mjs']);
    unawaited(stderr.addStream(process.stderr));
    final lines = StreamIterator(process.stdout.transform(utf8.decoder).transform(const LineSplitter()));
    while (await lines.moveNext()) {
      if (!lines.current.startsWith('{')) continue;
      final ready = jsonDecode(lines.current) as Map<String, dynamic>;
      return _Server._(process, lines, Uri.parse(ready['url'] as String), ready['data'] as String);
    }
    throw StateError('The service did not start');
  }

  Future<String> token(String sub, String nonce) async {
    _process.stdin.writeln('token $sub $nonce');
    await _lines.moveNext();
    return _lines.current;
  }

  /// What the maintainer does, with the maintainer's own command.
  Future<void> approve(String plan, int version) async {
    final done = await Process.run('node', ['service/review', '--persist-to', data, 'approve', plan, '$version']);
    expect(done.exitCode, 0, reason: '${done.stdout}${done.stderr}');
  }

  Future<void> stop() async {
    await _process.stdin.close();
    await _process.exitCode.timeout(const Duration(seconds: 20), onTimeout: () => _process.kill() ? -1 : -1);
  }
}

/// A phone: its own sign-in and session, talking over real HTTP.
Online _phone(_Server server, String sub) => Online(server.url, google: _Google(server, sub), vault: FakeVault());

class _Google extends FakeGoogle {
  _Google(this.server, this.sub);
  final _Server server;
  final String sub;

  @override
  Future<String?> idToken(String nonce) => server.token(sub, nonce);
}

Future<void> _signIn(Online phone, {required int year}) async {
  final token = (await phone.askGoogle())!;
  await expectLater(phone.signIn(token), throwsA(isA<Problem>().having((p) => p.code, 'code', 'birth_date_needed')));
  await phone.signIn(token, born: (year: year, month: 3));
}

void main() {
  useRealStore();
  final skip = Platform.environment['BRAWNO_STORY'] == null ? 'BRAWNO_STORY=1 runs it' : false;

  test(
    'publish, approve, find, follow, use, report, block and delete',
    () async {
      final server = await _Server.start();
      addTearDown(server.stop);
      final asha = _phone(server, 'asha-${DateTime.now().microsecondsSinceEpoch}');
      final ravi = _phone(server, 'ravi-${DateTime.now().microsecondsSinceEpoch}');

      await _signIn(asha, year: 1990);
      await _signIn(ravi, year: 1956);
      expect((asha.signedIn, asha.adult), (true, true));

      // A profile.
      await asha.change(
        'Profile',
        'PUT',
        '/v1/me/profile',
        body: {
          'name': 'Asha Menon',
          'handle': 'asha_lifts',
          'line': 'Strength for beginners',
          'town': 'Kochi',
          'links': [
            {'url': 'https://www.instagram.com/asha.lifts'},
          ],
        },
      );
      final me = await asha.api.me();
      expect(me.profile.name, 'Asha Menon');
      expect(me.profile.links, ['https://www.instagram.com/asha.lifts']);

      // Publish a workout from this phone, as the page does.
      final routine = await store.saveRoutine(
        routine: const Routine(
          id: 0,
          name: 'Legs',
          exercises: [
            RoutineExercise(
              section: Section.warmUp,
              exerciseId: 'arm-circles-front-back',
              notes: '',
              sets: [PlannedSet(setType: SetType.normal, target: Values(reps: 10), restS: 0)],
              alternatives: [],
            ),
            RoutineExercise(
              section: Section.workout,
              exerciseId: 'bodyweight-squat',
              notes: 'mind my knee',
              sets: [PlannedSet(setType: SetType.normal, target: Values(reps: 10), restS: 90)],
              alternatives: [],
            ),
          ],
        ),
      );
      final file = await store.writePlan(
        plan: publishable(
          Plan(
            title: 'Legs for starters',
            about: 'Twice a week.',
            author: '',
            place: Place.none,
            days: 1,
            week: const [],
            routines: await store.routines(),
          ),
        ),
      );
      final id = await store.publishId(account: asha.accountId!, week: false, id: routine);
      expect(await asha.change('Publish', 'PUT', '/v1/plans/$id', body: file), Sent.now);

      // It waits for a person, and is not listed until approved.
      final waiting = await asha.api.plan(id);
      expect(waiting.summary.status, PlanStatus.waiting);
      expect(waiting.file, isNot(contains('knee')));
      expect((await ravi.api.plans()).items, isEmpty);
      await server.approve(id, waiting.summary.version);

      // Ravi finds it in the same list as the shipped plans, and by searching.
      final lists = WithPublished(ravi, ShippedPlans());
      final found = (await lists.find(planFilter(oneDay: true), after: 'p:')).plans.single;
      expect((found.title, found.author, found.days, found.muscles), ('Legs for starters', 'Asha Menon', 1, 'Quads'));
      expect((await ravi.api.plans(search: 'starter')).items.single.id, id);
      final shared = (await found.open()).routines.single.exercises;
      expect(
        [for (final e in shared) (e.exerciseId, e.section)],
        [('arm-circles-front-back', Section.warmUp), ('bodyweight-squat', Section.workout)],
      );

      // Follows the author, and is counted.
      final asked = await ravi.api.profile('asha_lifts');
      expect(asked.follows, isFalse);
      await ravi.change('Follow', 'PUT', '/v1/follows/${asked.id}');
      expect((await ravi.api.profile('asha_lifts')).follows, isTrue);
      expect((await ravi.api.following()).items.single.name, 'Asha Menon');
      expect((await ravi.api.profilePlans('asha_lifts')).items.single.id, id);
      await ravi.change('Use', 'POST', '/v1/plans/$id/use', body: {'consent': true});
      expect((await ravi.api.plan(id)).summary.uses, 1);

      // Reports, then blocks: nothing of Asha's is seen any more.
      await ravi.change(
        'Report',
        'POST',
        '/v1/reports',
        body: {'about': 'plan', 'id': id, 'reason': 'other', 'note': 'A test'},
      );
      await ravi.change('Block', 'PUT', '/v1/blocks/${asked.id}');
      expect((await ravi.api.plans()).items, isEmpty);
      expect((await ravi.api.blocks()).items.single.name, 'Asha Menon');
      await expectLater(ravi.api.plan(id), throwsA(isA<Problem>().having((p) => p.code, 'code', 'not_found')));

      // A refusal comes back in words.
      await expectLater(
        ravi.change('Follow', 'PUT', '/v1/follows/${asked.id}'),
        throwsA(isA<Problem>().having((p) => p.sentence, 'sentence', endsWith('.'))),
      );

      // Signing out everywhere ends the session, and deleting removes it all.
      await ravi.signOutEverywhere();
      expect(ravi.signedIn, isFalse);
      await asha.deleteAccount();
      expect(asha.signedIn, isFalse);
      await expectLater(ravi.api.profile('asha_lifts'), throwsA(isA<Problem>()));
      expect(await store.outbox(account: me.profile.id), isEmpty);
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
