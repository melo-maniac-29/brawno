// Choices of what people see that could not be sent at once: the service must never end up showing more
// than was chosen, and nothing chosen may vanish without a word.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/shown.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/week/week.dart' show dateText;
import 'package:flutter_test/flutter_test.dart';

import 'fake.dart';
import '../progress_data.dart';
import '../support.dart';
import '../you_data.dart';

Future<void> removeWaiting(Online on) => forgetShown(on);
bool told(Online on) => shownDropped(on) != null;
bool waits(Online on) => waitingShown(on).more.isNotEmpty || waitingShown(on).less.isNotEmpty;
Online newPhone(FakeService service, FakeVault vault, DateTime Function() now) =>
    Online(Uri.parse('https://example.com'), google: FakeGoogle(), vault: vault, send: service.send, now: now);

const levels = ['nobody', 'friends', 'anyone'];

/// The service's own rules for what is shown.
Map<String, dynamic> merged(Map<String, dynamic> stored, Map<String, dynamic> asked) {
  final parts = [
    for (final part in ['year', 'lift', 'week'])
      if (asked[part] != null) part,
  ];
  final n = stored['n'] as int, sent = asked['n'] as int;
  if (sent > n) return {...stored, ...asked};
  Map<String, dynamic> less(String part) {
    final was = stored[part] as Map, now = asked[part] as Map;
    final who = levels.indexOf(now['for'] as String) < levels.indexOf(was['for'] as String) ? now['for'] : was['for'];
    return {'for': who, if (who != 'nobody' && was['data'] != null) 'data': was['data']};
  }

  final takes = parts.any((part) => (asked[part] as Map)['for'] == 'nobody') || asked['may_name'] == false;
  final narrows =
      parts.any((part) => less(part)['for'] != (stored[part] as Map)['for']) ||
      (stored['may_name'] == true && asked['may_name'] == false);
  return {
    ...stored,
    'n': takes || narrows ? (n > sent ? n : sent) + 1 : n,
    for (final part in parts) part: less(part),
    'may_name': (stored['may_name'] as bool) && (asked['may_name'] as bool? ?? true),
  };
}

Map<String, dynamic> nothing() => {
  'n': 0,
  'year': {'for': 'nobody'},
  'lift': {'for': 'nobody'},
  'week': {'for': 'nobody'},
  'may_name': false,
};

void main() {
  useRealStore();
  final now = DateTime(2026, 12, 30, 19);
  // The day it is, for tests that let time pass.
  var today = now;

  /// How many stories the random test plays; more with `--dart-define=SEEDS=5000`.
  const seeds = int.fromEnvironment('SEEDS', defaultValue: 300);
  late Map<String, dynamic> server;
  late FakeService service;

  /// Told of each thing the service takes.
  void Function(Map<String, dynamic> was, Map<String, dynamic> is_)? changedTo;

  /// What the next answers to a PUT do: null arrives, 'lost' arrives unanswered, else the error's code.
  final faults = <String?>[];

  Object? error(String code) => FakeService.error(
    const {'internal': 500, 'rate_limited': 429, 'timeout': 504, 'bad_request': 400, 'signed_out': 401}[code]!,
    code,
  );

  Object? put(Asked a) {
    final fault = faults.isEmpty ? null : faults.removeAt(0);
    if (fault != null && fault != 'lost') {
      return error(fault);
    }
    final was = server;
    server = merged(server, (a.body! as Map).cast<String, dynamic>());
    changedTo?.call(was, server);
    if (fault == 'lost') throw const SocketException('lost');
    return server;
  }

  /// What the next answers to a GET fail with.
  final down = <String>[];

  setUp(() {
    today = now;
    down.clear();
    server = nothing();
    faults.clear();
    changedTo = null;
    service = FakeService()
      ..answers['GET /v1/me/shown'] = ((Asked _) => down.isEmpty ? server : error(down.removeAt(0)))
      ..answers['PUT /v1/me/shown'] = put;
  });

  FakeVault vaultOf() => FakeVault()..text = jsonEncode({'token': 't', 'account': FakeService.myId, 'adult': true});

  Future<Online> phone(WidgetTester tester, [FakeVault? vault]) async {
    final part = newPhone(service, vault ?? vaultOf(), () => today);
    await tester.runAsync(part.load);
    addTearDown(part.dispose);
    return part;
  }

  Future<String?> attempt(WidgetTester tester, Online on, Shown Function(Shown) change) =>
      tester.runAsync<String?>(() async {
        try {
          await chooseShown(on, change, today);
        } on Problem catch (p) {
          return p.code;
        }
        return null;
      });

  Future<void> choose(WidgetTester tester, Online on, Graph g, Audience who) =>
      attempt(tester, on, (s) => s.withAudience(g, who));

  String sees(String part) => (server[part] as Map)['for'] as String;

  Future<void> trained(WidgetTester tester) => tester.core(() async {
    await lifted(DateTime(2026, 11, 3, 18), exercise: 'barbell-squat', grams: 60000);
    await lifted(DateTime(2026, 12, 22, 18), exercise: 'barbell-squat', grams: 75000);
  });

  for (final refused in [false, true]) {
    testWidgets('a choice removed, then another phone says Nobody: the next one shows nothing else'
        '${refused ? ', the first refused' : ''}', (tester) async {
      final a = await phone(tester), b = await phone(tester);
      await trained(tester);
      await choose(tester, a, Graph.year, Audience.friends);
      await tester.runAsync(() => loadShown(b));
      await tester.runAsync(() => agreeToShow(b, true));
      if (refused) {
        service.offline = true;
        await choose(tester, a, Graph.week, Audience.friends);
        service.offline = false;
        faults.add('bad_request');
        await tester.runAsync(a.flush);
        service.offline = true;
      } else {
        service.offline = true;
        await choose(tester, a, Graph.week, Audience.friends);
        await tester.runAsync(() => removeWaiting(a));
      }
      service.offline = false;
      await choose(tester, b, Graph.year, Audience.nobody);
      service.offline = true;
      await choose(tester, a, Graph.lift, Audience.friends);
      service.offline = false;
      await tester.runAsync(a.flush);
      expect((sees('year'), sees('week')), ('nobody', 'nobody'));
    });
  }

  testWidgets('a name turned on and the week hidden, offline, leave the year as it is', (tester) async {
    final a = await phone(tester);
    await trained(tester);
    await choose(tester, a, Graph.year, Audience.anyone);
    await choose(tester, a, Graph.week, Audience.friends);
    service.offline = true;
    await attempt(tester, a, (s) => s.copy(mayName: true));
    await choose(tester, a, Graph.week, Audience.nobody);
    service.offline = false;
    await tester.runAsync(a.flush);
    expect((sees('year'), sees('week'), server['may_name']), ('anyone', 'nobody', true));
  });

  for (final fault in ['timeout', 'internal', 'rate_limited']) {
    testWidgets('Nobody is kept and sent later when the service answers $fault', (tester) async {
      final a = await phone(tester);
      await trained(tester);
      await choose(tester, a, Graph.year, Audience.anyone);
      // Everything the service is asked fails, twice.
      faults.addAll([fault, fault]);
      down.addAll([fault, fault]);
      expect(await attempt(tester, a, (s) => s.withAudience(Graph.year, Audience.nobody)), isNull);
      expect(sees('year'), 'anyone');
      expect(cachedShown(a)!.of(Graph.year), Audience.nobody);
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(a.flush);
      }
      expect(sees('year'), 'nobody');
    });
  }

  testWidgets('the connection lost after the first of two is sent: the other waits and is shown so', (tester) async {
    final a = await phone(tester);
    await trained(tester);
    await choose(tester, a, Graph.year, Audience.friends);
    service.offline = true;
    await choose(tester, a, Graph.year, Audience.nobody);
    await choose(tester, a, Graph.week, Audience.friends);
    service.offline = false;
    changedTo = (_, _) => service.offline = true;
    await tester.runAsync(a.flush);
    expect((sees('year'), sees('week')), ('nobody', 'nobody'));
    expect(cachedShown(a)!.of(Graph.week), Audience.friends);
    expect(waits(a), isTrue);
    await attempt(tester, a, (s) => s.copy(mayName: true));
    service.offline = false;
    changedTo = null;
    await tester.runAsync(a.flush);
    await tester.runAsync(a.flush);
    expect((sees('year'), sees('week'), server['may_name']), ('nobody', 'friends', true));
  });

  testWidgets('the app closed after any write of the sending loses nothing', (tester) async {
    await trained(tester);
    for (var closedAfter = 0; closedAfter < 14; closedAfter++) {
      server = nothing();
      service.offline = false;
      final vault = _Closing()..text = vaultOf().text;
      final a = await phone(tester, vault);
      await choose(tester, a, Graph.year, Audience.anyone);
      service.offline = true;
      await choose(tester, a, Graph.year, Audience.friends);
      await choose(tester, a, Graph.week, Audience.friends);
      service.offline = false;
      // From here the phone keeps [closedAfter] writes more and then is closed: nothing later is
      // kept, and nothing later leaves it.
      vault.left = closedAfter;
      vault.closed = () => service.offline = true;
      await tester.runAsync(a.flush);
      final kept = FakeVault()..text = vault.text;
      service.offline = false;
      final again = await phone(tester, kept);
      await tester.runAsync(again.flush);
      await tester.runAsync(again.flush);
      expect((sees('year'), sees('week')), ('friends', 'friends'), reason: 'closed after $closedAfter writes');
      expect(told(again), isFalse, reason: 'closed after $closedAfter writes');
    }
  });

  for (final weekFirst in [false, true]) {
    testWidgets('a later Nobody from another phone is not undone by tries that failed'
        '${weekFirst ? ', for two parts' : ''}', (tester) async {
      final a = await phone(tester), b = await phone(tester);
      await trained(tester);
      await choose(tester, a, Graph.year, Audience.friends);
      await tester.runAsync(() => loadShown(b));
      await tester.runAsync(() => agreeToShow(b, true));
      service.offline = true;
      await choose(tester, a, Graph.year, Audience.nobody);
      await choose(tester, a, weekFirst ? Graph.week : Graph.year, Audience.friends);
      service.offline = false;
      if (weekFirst) {
        await choose(tester, b, Graph.week, Audience.friends);
        await choose(tester, b, Graph.week, Audience.nobody);
      } else {
        await choose(tester, b, Graph.year, Audience.nobody);
      }
      await tester.runAsync(a.flush);
      expect(sees(weekFirst ? 'week' : 'year'), 'nobody');
      expect(told(a), isTrue);
    });
  }

  testWidgets('the exercise picked stays with the choice when only who sees it changes', (tester) async {
    final a = await phone(tester);
    await trained(tester);
    await tester.core(() async {
      await lifted(DateTime(2026, 10, 6, 18), exercise: 'barbell-bench-press', grams: 40000);
      await lifted(DateTime(2026, 12, 1, 18), exercise: 'barbell-bench-press', grams: 50000);
    });
    await attempt(tester, a, (s) => s.withExercise('barbell-squat').withAudience(Graph.lift, Audience.friends));
    service.offline = true;
    await attempt(tester, a, (s) => s.withExercise('barbell-bench-press'));
    await choose(tester, a, Graph.lift, Audience.anyone);
    service.offline = false;
    await tester.runAsync(a.flush);
    expect(sees('lift'), 'anyone');
    expect(((server['lift'] as Map)['data'] as Map)['exercise'], 'barbell-bench-press');
  });

  testWidgets('a Nobody still waiting outlives a sign-in the service ends, for the same account alone', (tester) async {
    service.signsIn();
    final vault = vaultOf();
    final a = await phone(tester, vault);
    await trained(tester);
    await choose(tester, a, Graph.year, Audience.anyone);
    await choose(tester, a, Graph.week, Audience.friends);
    service.offline = true;
    await choose(tester, a, Graph.year, Audience.nobody);
    await choose(tester, a, Graph.week, Audience.nobody);
    service.offline = false;
    // The service no longer knows the session.
    service.answers['PUT /v1/me/shown'] = FakeService.error(401, 'signed_out');
    await tester.runAsync(a.flush);
    expect(a.signedIn, isFalse);
    service.answers['PUT /v1/me/shown'] = put;

    // Another account on the same phone neither sees nor sends it, also after a restart.
    service.answers['POST /v1/sessions'] = {'token': 'o', 'expires_at': 0, 'account_id': 'c' * 32};
    await tester.runAsync(() => a.signIn('other'));
    expect(waits(a), isFalse);
    expect(cachedShown(a), isNull);
    final sent = service.requests.where((r) => r.startsWith('PUT')).length;
    await tester.runAsync(a.flush);
    expect(service.requests.where((r) => r.startsWith('PUT')), hasLength(sent));
    service.answers['DELETE /v1/sessions/current'] = null;
    await tester.runAsync(a.signOut);

    final again = await phone(tester, vault);
    service.answers['POST /v1/sessions'] = {'token': 'n', 'expires_at': 0, 'account_id': FakeService.myId};
    await tester.runAsync(() => again.signIn('me'));
    await tester.runAsync(again.flush);
    expect((sees('year'), sees('week')), ('nobody', 'nobody'));
    expect(waits(again), isFalse);
  });

  testWidgets('a Nobody that comes in while the sender asks goes first and alone', (tester) async {
    final a = await phone(tester);
    await trained(tester);
    await choose(tester, a, Graph.year, Audience.friends);
    service.offline = true;
    await choose(tester, a, Graph.week, Audience.friends);
    service.offline = false;
    // Put into the record while the GET is under way. A choice on the page waits its turn behind the
    // sender, so it cannot be made to come in here from outside.
    var first = true;
    service.answers['GET /v1/me/shown'] = (Asked _) {
      if (first) ((a.kept['see'] as Map)['wants'] as Map)['year'] = {'for': 'nobody'};
      first = false;
      return server;
    };
    final bodies = <Map<dynamic, dynamic>>[];
    service.answers['PUT /v1/me/shown'] = (Asked asked) {
      bodies.add(asked.body! as Map);
      return put(asked);
    };
    await tester.runAsync(() => sendShown(a));
    expect(bodies.first.keys, unorderedEquals(['n', 'year']));
    expect((sees('year'), sees('week')), ('nobody', 'friends'));
  });

  testWidgets('the exercise picked stays when the graph is hidden and shown again', (tester) async {
    final a = await phone(tester);
    await trained(tester);
    await tester.core(() async {
      await lifted(DateTime(2026, 10, 6, 18), exercise: 'barbell-bench-press', grams: 40000);
      await lifted(DateTime(2026, 12, 1, 18), exercise: 'barbell-bench-press', grams: 50000);
    });
    await attempt(tester, a, (s) => s.withExercise('barbell-squat').withAudience(Graph.lift, Audience.friends));
    service.offline = true;
    await attempt(tester, a, (s) => s.withExercise('barbell-bench-press'));
    await choose(tester, a, Graph.lift, Audience.nobody);
    await choose(tester, a, Graph.lift, Audience.anyone);
    service.offline = false;
    await tester.runAsync(a.flush);
    await tester.runAsync(a.flush);
    expect(sees('lift'), 'anyone');
    expect(((server['lift'] as Map)['data'] as Map)['exercise'], 'barbell-bench-press');
  });

  testWidgets('the exercise picked arrives when fewer are to see it', (tester) async {
    final a = await phone(tester);
    await trained(tester);
    await tester.core(() async {
      await lifted(DateTime(2026, 10, 6, 18), exercise: 'barbell-bench-press', grams: 40000);
      await lifted(DateTime(2026, 12, 1, 18), exercise: 'barbell-bench-press', grams: 50000);
    });
    await attempt(tester, a, (s) => s.withExercise('barbell-squat').withAudience(Graph.lift, Audience.anyone));
    service.offline = true;
    await attempt(tester, a, (s) => s.withExercise('barbell-bench-press'));
    await choose(tester, a, Graph.lift, Audience.friends);
    service.offline = false;
    await tester.runAsync(a.flush);
    expect(sees('lift'), 'friends');
    expect(((server['lift'] as Map)['data'] as Map)['exercise'], 'barbell-bench-press');
    expect(waits(a), isFalse);
  });

  testWidgets('a refusal does not take along the note of what was changed elsewhere', (tester) async {
    final a = await phone(tester), b = await phone(tester);
    await trained(tester);
    await choose(tester, a, Graph.year, Audience.friends);
    service.offline = true;
    await attempt(tester, a, (s) => s.copy(mayName: true));
    service.offline = false;
    await tester.runAsync(() => loadShown(b));
    await tester.runAsync(() => agreeToShow(b, true));
    await choose(tester, b, Graph.week, Audience.friends);
    faults.add('bad_request');
    expect(await attempt(tester, a, (s) => s.withAudience(Graph.year, Audience.anyone)), 'bad_request');
    expect(shownDropped(a), isEmpty);
    await tester.runAsync(() => forgetDropped(a));
    expect(shownDropped(a), isNull);
  });

  testWidgets('choices, removals, lost answers, restarts and a second phone, in any order', (tester) async {
    await trained(tester);
    await tester.core(() async {
      await lifted(DateTime(2026, 10, 6, 18), exercise: 'barbell-bench-press', grams: 40000);
      await lifted(DateTime(2026, 12, 1, 18), exercise: 'barbell-bench-press', grams: 50000);
    });
    service.signsIn();
    // What broke it, so that it can be played again.
    var story = <String>[];
    // Which phone asks, what each part was last chosen as and when, and what reached the service.
    var at = 0, clock = 0;
    final chosen = [<String, ({int when, int level, bool lowers})>{}, <String, ({int when, int level, bool lowers})>{}];
    final reached = <String, int>{};
    final last = <String, ({int when, int level, bool lowers})>{};
    final pending = [<String, ({int level, bool lowers})>{}, <String, ({int level, bool lowers})>{}];
    // The test's own knowledge of each phone: what the service last answered it, the exercise it picked
    // and has not seen arrive, and whether its person agreed to show this phone's training.
    final heard = <Map<String, dynamic>?>[null, null];
    final picked = <String?>[null, null];
    final agreed = [false, false];
    int level(Object? state, String part) => part == 'may_name'
        ? ((state! as Map)['may_name'] == true ? 1 : 0)
        : levels.indexOf(((state! as Map)[part] as Map)['for'] as String);
    String? exerciseOf(Map<String, dynamic> state) => ((state['lift'] as Map)['data'] as Map?)?['exercise'] as String?;
    const parts = ['year', 'lift', 'week', 'may_name'];
    const exercises = ['barbell-squat', 'barbell-bench-press'];
    void hears() {
      heard[at] = server;
      if (exerciseOf(server) == picked[at]) picked[at] = null;
    }

    service.answers['GET /v1/me/shown'] = (Asked _) {
      if (down.isNotEmpty) return error(down.removeAt(0));
      hears();
      return server;
    };
    service.answers['PUT /v1/me/shown'] = (Asked a) {
      final body = (a.body! as Map).cast<String, dynamic>();
      final was = server;
      final fault = faults.firstOrNull;
      final sent = ((body['lift'] as Map?)?['data'] as Map?)?['exercise'];
      if (sent != null && picked[at] != null) {
        expect(sent, picked[at], reason: 'another exercise than the one picked: $story');
      }
      // Refused: the person is told, and nothing of it is waited for any longer.
      if (fault == 'bad_request') {
        for (final part in body.keys) {
          pending[at].remove(part);
          last.remove(part);
        }
        if (body.containsKey('lift')) picked[at] = null;
      }
      final answer = put(a);
      if (fault == null) hears();
      if (identical(was, server)) return answer;
      for (final part in parts) {
        if (!body.containsKey(part)) continue;
        final mine = chosen[at][part];
        if (level(server, part) > level(was, part)) {
          expect(mine, isNotNull, reason: '$part rose with nothing chosen: $story');
          expect(level(server, part), lessThanOrEqualTo(mine!.level), reason: '$part more than chosen: $story');
          expect(mine.when, greaterThanOrEqualTo(reached[part] ?? 0), reason: '$part over a later choice: $story');
        }
        if (mine != null && level(server, part) <= mine.level) reached[part] = max(reached[part] ?? 0, mine.when);
      }
      return answer;
    };

    // The two that once broke it are played as they were: without the events added since.
    for (final (seed, more) in [for (var s = 0; s < seeds; s++) (s, true), (1611, false), (4716, false)]) {
      final random = Random(seed);
      // Of its own, so that the added events leave the rest of a story as it was.
      final extra = Random(seed + 1000003);
      server = nothing();
      faults.clear();
      down.clear();
      reached.clear();
      last.clear();
      today = now;
      final added = <int>[];
      story = ['seed $seed${more ? '' : ' plain'}'];
      final vaults = [vaultOf(), vaultOf()];
      final offline = [false, false];
      final phones = <Online>[];
      for (var i = 0; i < 2; i++) {
        chosen[i].clear();
        pending[i].clear();
        heard[i] = picked[i] = null;
        agreed[i] = false;
        phones.add(newPhone(service, vaults[i], () => today));
        await tester.runAsync(phones[i].load);
      }

      /// What has arrived, or was said to the person, waits no longer.
      void settle() {
        for (var i = 0; i < 2; i++) {
          if (shownDropped(phones[i]) != null) {
            pending[i].clear();
            picked[i] = null;
          }
          // Signed out by the service: the person knows, and only what takes away is still to go.
          if (!phones[i].signedIn) {
            pending[i].removeWhere((_, one) => !one.lowers);
            picked[i] = null;
            agreed[i] = false;
          }
          pending[i].removeWhere(
            (part, one) => one.lowers ? level(server, part) <= one.level : level(server, part) == one.level,
          );
        }
      }

      Future<void> signIn(int i) async {
        at = i;
        story.add('$i signs in again');
        await tester.runAsync(() => phones[i].signIn('me'));
        await tester.runAsync(phones[i].flush);
      }

      /// A choice on the page of phone [at], as `chooses` but for any change. [noted] is called with
      /// what the page showed.
      Future<String?> choosing(Online on, Shown Function(Shown) change, void Function(Shown) noted) async {
        Future<String?> go() => attempt(tester, on, (s) {
          noted(s);
          return change(s);
        });
        var code = await go();
        if (code == 'ask_first') {
          await tester.runAsync(() => agreeToShow(on, true));
          agreed[at] = true;
          code = await go();
        }
        return code;
      }

      for (var step = 0; step < 12; step++) {
        at = random.nextInt(2);
        final on = phones[at];
        service.offline = offline[at];
        if (more && !on.signedIn && !offline[at] && extra.nextBool()) await signIn(at);
        if (more) {
          switch (extra.nextInt(12)) {
            case 0:
              faults.add('bad_request');
              story.add('the next sending is refused');
            case 1:
              (extra.nextBool() ? faults : down).add('signed_out');
              story.add('the sign-in of $at is about to end');
            case 2:
              final days = 1 + extra.nextInt(9);
              today = DateTime(today.year, today.month, today.day + days, 19);
              story.add('$days days pass');
              if (extra.nextBool()) {
                await tester.core(() async {
                  added.add(
                    await lifted(
                      DateTime(today.year, today.month, today.day - 1, 18),
                      exercise: exercises[extra.nextInt(2)],
                      grams: 40000 + 2500 * extra.nextInt(20),
                    ),
                  );
                });
              }
            case 3 || 4:
              final exercise = exercises[extra.nextInt(2)];
              story.add('$at picks $exercise');
              var seenBy = false, differs = false;
              final code = await choosing(on, (s) => s.withExercise(exercise), (s) {
                seenBy = s.of(Graph.lift) != Audience.nobody;
                differs = s.data[Graph.lift]?['exercise'] != exercise;
                // Noted before it is sent: the service is asked while this runs.
                if (differs) picked[at] = seenBy ? exercise : null;
              });
              if (code != null) {
                picked[at] = null;
              } else if (differs && seenBy) {
                agreed[at] = true;
              }
              settle();
          }
        }
        switch (random.nextInt(10)) {
          case 0 || 1 || 2 || 3:
            final part = parts[random.nextInt(4)];
            final to = random.nextInt(part == 'year' || part == 'lift' ? 3 : 2);
            if (random.nextInt(4) == 0) faults.add('lost');
            // Or the service is in trouble, when asked or when sent to.
            if (random.nextInt(8) == 0) faults.add(const ['internal', 'timeout', 'rate_limited'][random.nextInt(3)]);
            if (random.nextInt(8) == 0) down.add(const ['internal', 'timeout'][random.nextInt(2)]);
            story.add('$at chooses $part $to${faults.isEmpty ? '' : ', answer lost'}');
            final before = chosen[at][part];
            var differs = true, noted = false, lowers = false, gives = false;
            final code = await choosing(
              on,
              (s) => part == 'may_name'
                  ? s.copy(mayName: to == 1)
                  : s.withAudience(Graph.values.byName(part), Audience.values[to]),
              (s) {
                final had = level(s.toJson(), part);
                differs = had != to;
                gives = part != 'may_name' && to > had;
                // Against what the service last answered this phone: a choice that only takes from that.
                final answer = heard[at];
                lowers = answer != null && (to == 0 || to < level(answer, part));
                noted = true;
                // Noted before it is sent: the service is asked while this runs.
                if (differs) chosen[at][part] = (when: ++clock, level: to, lowers: lowers);
              },
            );
            // Kept although the sign-in ended on the way, when it only takes away.
            final held = code == null || code == 'signed_out' && noted && lowers;
            if (!held) {
              if (before == null) {
                chosen[at].remove(part);
              } else {
                chosen[at][part] = before;
              }
            } else if (differs) {
              pending[at][part] = (level: to, lowers: lowers);
              last[part] = chosen[at][part]!;
              if (gives) agreed[at] = true;
              if (part == 'lift' && to == 0) picked[at] = null;
            }
          case 4:
            story.add('$at removes what waits');
            for (final part in waitingShown(on).more) {
              pending[at].remove(part);
              if (part == 'lift') picked[at] = null;
            }
            await tester.runAsync(() => removeWaiting(on));
          case 5:
            offline[at] = !offline[at];
            story.add('$at ${offline[at] ? 'loses' : 'finds'} the internet');
          case 6:
            story.add('$at is closed and opened');
            on.dispose();
            phones[at] = newPhone(service, vaults[at], () => today);
            await tester.runAsync(phones[at].load);
          case 7:
            story.add('$at sends what waits');
            if (random.nextBool()) faults.add('lost');
            await tester.runAsync(on.flush);
          case 8:
            story.add('$at opens the page');
            await tester.runAsync(() => loadShown(on));
          default:
            story.add('$at does its weekly sending');
            await tester.runAsync(() => refreshShown(on, today));
        }
        settle();
        faults.clear();
        down.clear();
      }
      // Both come online and are signed in, and everything that waits goes out.
      service.offline = false;
      for (var i = 0; i < 2; i++) {
        if (!phones[i].signedIn) await signIn(i);
      }
      for (var round = 0; round < 3; round++) {
        for (at = 0; at < 2; at++) {
          await tester.runAsync(phones[at].flush);
          settle();
        }
      }
      for (var i = 0; i < 2; i++) {
        expect(waits(phones[i]), isFalse, reason: 'still waits: $story');
        expect(pending[i], isEmpty, reason: 'phone $i: gone without a word: $story, $server');
        if (picked[i] != null && level(server, 'lift') > 0) {
          expect(exerciseOf(server), picked[i], reason: 'phone $i: the exercise picked is gone: $story, $server');
        }
      }
      // What was chosen last of all and only takes away has arrived, whatever else happened.
      for (final MapEntry(key: part, value: one) in last.entries) {
        if (one.lowers) expect(level(server, part), lessThanOrEqualTo(one.level), reason: '$part not taken: $story');
      }
      // Weeks later, a phone whose person agreed sends the year anew when it is next open.
      if (more) {
        today = DateTime(today.year, today.month, today.day + 14, 19);
        final monday = DateTime(today.year, today.month, today.day - today.weekday + 1);
        for (at = 0; at < 2; at++) {
          if (!agreed[at] || level(server, 'year') == 0) continue;
          await tester.runAsync(() => refreshShown(phones[at], today));
          settle();
          expect(
            ((server['year'] as Map)['data'] as Map?)?['to'],
            dateText(DateTime(monday.year, monday.month, monday.day - 7)),
            reason: 'phone $at: the year is old: $story, $server',
          );
          break;
        }
      }
      for (final one in phones) {
        one.dispose();
      }
      if (added.isNotEmpty) {
        await tester.core(() async {
          for (final id in added) {
            await store.deleteWorkout(id: id);
          }
        });
      }
    }
  }, timeout: const Timeout(Duration(minutes: 60)));
}

/// A vault of a phone that is closed after [left] more writes.
class _Closing extends FakeVault {
  int? left;
  void Function()? closed;

  @override
  Future<void> write(String value) async {
    if (left == 0) return;
    await super.write(value);
    if (left != null && (left = left! - 1) == 0) closed?.call();
  }
}
