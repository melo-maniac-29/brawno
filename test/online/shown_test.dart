// What a profile's graphs send: worked out on the phone, weeks that are over, and nothing of a day or a time.
import 'dart:convert';
import 'dart:io';

import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/shown.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' as core;
import 'package:fit_app/ui/dates.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake.dart';
import '../progress_data.dart';
import '../support.dart';
import '../you_data.dart';

/// A session of one exercise with sets of (grams, reps).
core.ExerciseSession session(DateTime at, List<(int, int)> sets, {core.SetType type = core.SetType.normal}) =>
    core.ExerciseSession(
      workoutId: at.millisecondsSinceEpoch,
      startedMs: at.millisecondsSinceEpoch,
      sets: [for (final (grams, reps) in sets) core.Values(weightGrams: grams, reps: reps)],
      setTypes: [for (final _ in sets) type],
    );

/// What the service keeps after [asked]: a part left out stays. A newer request is done as sent; any
/// other only takes away, and its `n` goes above both where it says nobody or no.
Map<String, dynamic> _merged(Map<String, dynamic> stored, Map<String, dynamic> asked) {
  if ((asked['n'] as int) > (stored['n'] as int)) return {...stored, ...asked};
  const order = ['nobody', 'friends', 'anyone'];
  final parts = [
    for (final part in ['year', 'lift', 'week'])
      if (asked[part] != null) part,
  ];
  Map<String, dynamic> less(String part) {
    final was = stored[part] as Map, now = (asked[part] as Map);
    final who = order.indexOf(now['for'] as String) < order.indexOf(was['for'] as String) ? now['for'] : was['for'];
    return {'for': who, if (who != 'nobody' && was['data'] != null) 'data': was['data']};
  }

  final takes = parts.any((part) => (asked[part] as Map)['for'] == 'nobody') || asked['may_name'] == false;
  final narrows =
      parts.any((part) => less(part)['for'] != (stored[part] as Map)['for']) ||
      (stored['may_name'] == true && asked['may_name'] == false);
  final n = stored['n'] as int, sent = asked['n'] as int;
  return {
    ...stored,
    'n': takes || narrows ? (n > sent ? n : sent) + 1 : n,
    for (final part in parts) part: less(part),
    'may_name': (stored['may_name'] as bool) && (asked['may_name'] as bool? ?? true),
  };
}

void main() {
  useRealStore();
  // A Wednesday, in the week of Monday 28 December 2026.
  final now = DateTime(2026, 12, 30, 19);

  group('the year', () {
    test('has one number for each week that is over, and ends on its Monday', () {
      final year = yearData([
        DateTime(2026, 12, 7),
        DateTime(2026, 12, 21),
        DateTime(2026, 12, 21),
        DateTime(2026, 12, 27),
        // This week, still running.
        DateTime(2026, 12, 28),
        DateTime(2026, 12, 30),
      ], now)!;
      expect(year, {'weeks': '${'-' * 49}103', 'to': '2026-12-21'});
    });

    test('nine stands for nine or more', () {
      final year = yearData([for (var i = 0; i < 12; i++) DateTime(2026, 12, 22)], now)!;
      expect(year['weeks'], endsWith('9'));
    });

    test('over New Year the last week is the one that began in the old year', () {
      final days = [DateTime(2026, 12, 29), DateTime(2027, 1, 2), DateTime(2027, 1, 5)];
      final year = yearData(days, DateTime(2027, 1, 6))!;
      expect(year['to'], '2026-12-28');
      expect(year['weeks'], endsWith('-2'));
    });

    test('there is none before a week has ended, nor after 52 weeks without a workout', () {
      expect(yearData([], now), isNull);
      expect(yearData([DateTime(2026, 12, 29)], now), isNull);
      expect(yearData([DateTime(2025, 1, 6)], now), isNull);
    });

    test('a clock put back sends nothing of what is then ahead of it', () {
      // Trained on the 30th, and the clock then says a week earlier.
      final year = yearData([DateTime(2026, 12, 14), DateTime(2026, 12, 30)], DateTime(2026, 12, 23))!;
      expect(year, {'weeks': '${'-' * 51}1', 'to': '2026-12-14'});
    });
  });

  group('one exercise', () {
    test('has the heaviest weight of each month for the reps done most', () {
      final lift = liftData('barbell-squat', [
        session(DateTime(2026, 12, 21), [(72500, 5), (75000, 5), (90000, 1)]),
        session(DateTime(2026, 10, 5), [(60000, 5), (62500, 5)]),
        session(DateTime(2026, 9, 1), [(20000, 5)], type: core.SetType.warmUp),
      ], now)!;
      expect(lift, {
        'exercise': 'barbell-squat',
        'reps': 5,
        'from': '2026-10',
        'weights': [62500, null, 75000],
      });
    });

    test('leaves out the running week, months older than a year, and no weight', () {
      final sessions = [
        session(DateTime(2026, 12, 29), [(100000, 5)]),
        session(DateTime(2026, 12, 1), [(50000, 5)]),
        session(DateTime(2026, 11, 2), [(45000, 5), (0, 5)]),
        session(DateTime(2025, 12, 30), [(10000, 5)]),
      ];
      expect(liftData('x', sessions, now)!['weights'], [45000, 50000]);
    });

    test('needs weights in two months', () {
      expect(
        liftData('x', [
          session(DateTime(2026, 12, 1), [(50000, 5)]),
        ], now),
        isNull,
      );
      expect(
        liftData('x', [
          session(DateTime(2026, 12, 1), [(0, 5)]),
        ], now),
        isNull,
      );
    });
  });

  group('the week', () {
    core.DayPlan day(int i, {int? routine}) => core.DayPlan(
      day: i,
      date: '2026-12-${28 + i}',
      routineId: routine,
      changed: false,
      plannedDone: false,
      missed: false,
      madeUp: false,
    );
    core.WorkoutSummary done(DateTime at, String name) => core.WorkoutSummary(
      id: at.millisecondsSinceEpoch,
      name: name,
      startedMs: at.millisecondsSinceEpoch,
      endedMs: at.millisecondsSinceEpoch,
      sets: 1,
      exerciseIds: const [],
      counts: true,
    );

    test('has each day with the name of the workout and how many were done', () {
      final week = weekData(
        [day(0, routine: 1), day(1), day(2), day(3), day(4, routine: 2), day(5), day(6)],
        {1: 'Upper', 2: 'Legs'},
        [
          done(DateTime(2026, 12, 28, 8), 'Upper'),
          done(DateTime(2026, 12, 28, 20), 'A run'),
          done(DateTime(2026, 12, 30), 'Core'),
        ],
        now,
      );
      expect(week, {
        'of': '2026-12-28',
        'days': [
          {'name': 'Upper', 'done': 2},
          null,
          {'name': 'Core', 'done': 1},
          null,
          {'name': 'Legs', 'done': 0},
          null,
          null,
        ],
      });
      expect(jsonEncode(week), isNot(matches(RegExp(r'\d{9}'))), reason: 'no time of day');
    });

    test('a long name is cut between letters at 60 bytes', () {
      expect(shortName('a' * 80), 'a' * 60);
      final malayalam = 'കാ' * 40;
      final cut = shortName(malayalam);
      expect(utf8.encode(cut).length, lessThanOrEqualTo(60));
      expect(cut, 'കാ' * 10);
      expect(shortName('  Legs \n and   back '), 'Legs and back');
      expect(shortName('\n'), 'Workout');
      // A quotation mark and a backslash are written with two bytes each.
      expect(shortName('"' * 40), '"' * 30);
      expect(shortName('Push\u200b day'), 'Push day');
    });

    testWidgets('every name it gives is one the service takes', (tester) async {
      const tricky = [
        'Push\u200b day',
        '\u200dLegs',
        'Legs\u200c',
        'A \u200d B',
        '\ufe0f',
        '\u{e0101}x',
        'x\u00ad\u202ey\u2800z',
        '\u3164',
        '👨\u200d👩\u200d👧 day',
        'കാ\u200d\u200d',
        '\ufeff',
        'a\u0085b\u2028c',
      ];
      final shipped = File('assets/plans/dumbbells-1-01-full-body.json').readAsStringSync();
      for (final name in [...tricky, '"\\' * 50, '${'a' * 59}👨\u200d👩', '${'a' * 56}\u200d\u200d\u200dbbbb']) {
        final cut = shortName(name);
        expect(utf8.encode(jsonEncode(cut)).length - 2, lessThanOrEqualTo(60), reason: jsonEncode(name));
        // The rule for a name in a plan is the service's own.
        // A ready plan with one workout, under that name.
        final plan = jsonDecode(shipped) as Map<String, dynamic>;
        ((plan['routines'] as List).first as Map)['name'] = cut;
        final read = await tester.runAsync(() => store.readPlan(json: jsonEncode(plan)));
        expect(read!.routines.first.name, cut, reason: jsonEncode(name));
      }
    });
  });

  test('all three together are well under 1 KB', () {
    final shown = Shown(
      n: 1000000000,
      who: const {Graph.year: Audience.anyone, Graph.lift: Audience.anyone, Graph.week: Audience.friends},
      data: {
        Graph.year: {'weeks': '9' * 52, 'to': '2026-12-21'},
        Graph.lift: {'exercise': 'x' * 40, 'reps': 100, 'from': '2026-01', 'weights': List.filled(12, 1999999)},
        Graph.week: {
          'of': '2026-12-28',
          'days': List.filled(7, {'name': 'a' * 60, 'done': 9}),
        },
      },
      mayName: true,
    );
    expect(utf8.encode(jsonEncode(shown.toJson())).length, lessThanOrEqualTo(1024));
    expect(Shown.fromJson(shown.toJson()).toJson(), shown.toJson());
  });

  group('two phones of one account', () {
    late Map<String, dynamic> server;
    late FakeService service;

    Map<String, dynamic> nothing() => {
      'n': 0,
      'year': {'for': 'nobody'},
      'lift': {'for': 'nobody'},
      'week': {'for': 'nobody'},
      'may_name': false,
    };

    setUp(() {
      server = nothing();
      service = FakeService()
        ..answers['GET /v1/me/shown'] = ((Asked _) => server)
        ..answers['PUT /v1/me/shown'] = (Asked a) => server = _merged(server, (a.body! as Map).cast<String, dynamic>());
    });

    /// A phone, [fresh] as after installing anew.
    Future<Online> phone(WidgetTester tester) async {
      final vault = FakeVault()..text = jsonEncode({'token': 't', 'account': FakeService.myId, 'adult': true});
      final part = Online(
        Uri.parse('https://example.com'),
        google: FakeGoogle(),
        vault: vault,
        send: service.send,
        now: () => now,
      );
      await tester.runAsync(part.load);
      return part;
    }

    Future<void> choose(WidgetTester tester, Online on, Graph g, Audience who) =>
        tester.runAsync(() => chooseShown(on, (s) => s.withAudience(g, who), now));

    String whoSeesTheYear() => (server['year'] as Map)['for'] as String;
    Iterable<Asked> puts() => service.asked.where((a) => a.method == 'PUT');

    testWidgets('n is the last answer plus one, never a time', (tester) async {
      final one = await phone(tester);
      await choose(tester, one, Graph.week, Audience.friends);
      await choose(tester, one, Graph.week, Audience.nobody);
      expect([for (final a in puts()) (a.body! as Map)['n']], [1, 2]);
    });

    testWidgets('nobody chosen on one is not undone by the other’s weekly sending', (tester) async {
      final one = await phone(tester), two = await phone(tester);
      await tester.core(() => lifted(DateTime(2026, 12, 22, 18)));
      await choose(tester, one, Graph.year, Audience.anyone);
      await choose(tester, two, Graph.year, Audience.nobody);
      final sent = puts().length;
      await tester.runAsync(() => refreshShown(one, DateTime(2027, 1, 4)));
      expect(whoSeesTheYear(), 'nobody');
      expect(puts().length, sent);
      expect(cachedShown(one)!.of(Graph.year), Audience.nobody);
    });

    testWidgets('a phone that was offline does not bring back what was since taken away', (tester) async {
      final one = await phone(tester), two = await phone(tester);
      await tester.core(() => lifted(DateTime(2026, 12, 22, 18)));
      await choose(tester, one, Graph.year, Audience.friends);
      // The second knows of it, was told its training may be shown, and goes offline.
      await tester.runAsync(() => loadShown(two));
      await tester.runAsync(() => agreeToShow(two, true));
      await choose(tester, one, Graph.year, Audience.nobody);
      service.offline = true;
      await choose(tester, two, Graph.year, Audience.anyone);
      service.offline = false;
      await tester.runAsync(two.flush);
      expect(whoSeesTheYear(), 'nobody');
      // It takes the answer over, and sends again only when the person chooses again.
      expect(cachedShown(two)!.of(Graph.year), Audience.nobody);
      final sent = puts().length;
      await tester.runAsync(() => refreshShown(two, DateTime(2027, 1, 4)));
      expect(puts().length, sent);
      await choose(tester, two, Graph.year, Audience.friends);
      expect(whoSeesTheYear(), 'friends');
    });

    /// The service does what is asked, and the answer never arrives.
    void loseNextAnswer() => service.answers['PUT /v1/me/shown'] = (Asked a) {
      server = _merged(server, (a.body! as Map).cast<String, dynamic>());
      service.answers['PUT /v1/me/shown'] = (Asked b) =>
          server = _merged(server, (b.body! as Map).cast<String, dynamic>());
      throw const SocketException('lost');
    };

    String whoSees(String part) => (server[part] as Map)['for'] as String;

    /// Another phone says Nobody for everything, having last seen [n].
    void elsewhereNobody({required int n}) => server = _merged(server, {...nothing(), 'n': n + 1});

    testWidgets('a choice still waiting keeps its n, so it cannot go over a later Nobody', (tester) async {
      final two = await phone(tester);
      await tester.core(() => lifted(DateTime(2026, 12, 22, 18)));
      await tester.runAsync(() => loadShown(two));
      service.offline = true;
      await choose(tester, two, Graph.week, Audience.friends);
      // A second choice while the first waits takes its place, and counts no further.
      await choose(tester, two, Graph.year, Audience.friends);
      // Another phone says Nobody, which changes nothing that this one has seen.
      elsewhereNobody(n: 0);
      service.offline = false;
      await tester.runAsync(two.flush);
      expect((whoSees('week'), whoSees('year')), ('nobody', 'nobody'));
      expect(cachedShown(two)!.of(Graph.week), Audience.nobody);
      expect(shownDropped(two), isNotNull);
      two.dispose();
    });

    testWidgets('after a lost answer the next choice goes through', (tester) async {
      final one = await phone(tester);
      await tester.core(() => lifted(DateTime(2026, 12, 22, 18)));
      loseNextAnswer();
      await choose(tester, one, Graph.year, Audience.friends);
      expect(whoSees('year'), 'friends');
      service.offline = true;
      await choose(tester, one, Graph.year, Audience.anyone);
      service.offline = false;
      await tester.runAsync(one.flush);
      expect(whoSees('year'), 'anyone');
      expect(shownDropped(one), isNull);
      // And chosen with internet, straight after a lost one.
      loseNextAnswer();
      await choose(tester, one, Graph.week, Audience.friends);
      await choose(tester, one, Graph.year, Audience.friends);
      expect((whoSees('year'), whoSees('week')), ('friends', 'friends'));
      expect(shownDropped(one), isNull);
      one.dispose();
    });

    testWidgets('after a lost answer, what another phone chose meanwhile stands', (tester) async {
      final one = await phone(tester);
      await tester.core(() => lifted(DateTime(2026, 12, 22, 18)));
      loseNextAnswer();
      await choose(tester, one, Graph.year, Audience.friends);
      elsewhereNobody(n: 1);
      await tester.runAsync(one.flush);
      expect(whoSees('year'), 'nobody');
      expect(shownDropped(one), isNotNull);
      one.dispose();
    });

    testWidgets('a choice that waited does not bring back a profile since hidden', (tester) async {
      final one = await phone(tester);
      await tester.core(() => lifted(DateTime(2026, 12, 22, 18)));
      await choose(tester, one, Graph.year, Audience.friends);
      service.offline = true;
      await choose(tester, one, Graph.week, Audience.friends);
      // A maintainer hides the profile.
      server = {...nothing(), 'n': (server['n'] as int) + 1};
      service.offline = false;
      await tester.runAsync(one.flush);
      expect((whoSees('year'), whoSees('week')), ('nobody', 'nobody'));
      expect(cachedShown(one)!.any, isFalse);
      expect(shownDropped(one), isNotNull);
      one.dispose();
    });

    List<Map<String, dynamic>> bodies() => [for (final a in puts()) (a.body! as Map).cast<String, dynamic>()];

    Future<void> trained(WidgetTester tester) => tester.core(() async {
      await lifted(DateTime(2026, 11, 3, 18), exercise: 'barbell-squat', grams: 60000);
      await lifted(DateTime(2026, 12, 22, 18), exercise: 'barbell-squat', grams: 75000);
    });

    testWidgets('a choice that only takes away sends that and nothing else', (tester) async {
      final one = await phone(tester);
      await trained(tester);
      await choose(tester, one, Graph.year, Audience.anyone);
      await choose(tester, one, Graph.week, Audience.friends);
      await tester.runAsync(() => chooseShown(one, (s) => s.copy(mayName: true), now));
      // Neither what is stored of the rest nor what the clock says can stand in its way.
      await tester.runAsync(
        () => chooseShown(one, (s) => s.withAudience(Graph.week, Audience.nobody), DateTime(2027, 1, 20)),
      );
      expect(bodies().last, {
        'n': 4,
        'week': {'for': 'nobody'},
      });
      await tester.runAsync(() => chooseShown(one, (s) => s.copy(mayName: false), now));
      expect(bodies().last, {'n': 5, 'may_name': false});
      expect(whoSees('year'), 'anyone');
      // Narrower: that alone first, and what there is to show comes after.
      service.asked.clear();
      await choose(tester, one, Graph.year, Audience.friends);
      expect(bodies().first, {
        'n': 6,
        'year': {'for': 'friends'},
      });
      expect(((server['year'] as Map)['data'] as Map)['to'], '2026-12-21');
      expect(whoSees('year'), 'friends');
    });

    testWidgets('a name the service refuses never stands between a person and Nobody', (tester) async {
      final one = await phone(tester);
      await trained(tester);
      await choose(tester, one, Graph.year, Audience.anyone);
      await choose(tester, one, Graph.week, Audience.friends);
      service.answers['PUT /v1/me/shown'] = (Asked a) {
        final body = (a.body! as Map).cast<String, dynamic>();
        if ((body['week'] as Map?)?['data'] != null) return FakeService.error(400, 'bad_request');
        return server = _merged(server, body);
      };
      await choose(tester, one, Graph.year, Audience.nobody);
      expect(whoSees('year'), 'nobody');
    });

    testWidgets('what takes away and what gives, chosen while offline, both arrive', (tester) async {
      final one = await phone(tester);
      await trained(tester);
      await choose(tester, one, Graph.year, Audience.friends);
      service.offline = true;
      await choose(tester, one, Graph.year, Audience.nobody);
      await choose(tester, one, Graph.week, Audience.friends);
      service.offline = false;
      await tester.runAsync(one.flush);
      expect((whoSees('year'), whoSees('week')), ('nobody', 'friends'));
      expect(shownDropped(one), isNull);
      // And the other way round: given and taken back before either went.
      service.offline = true;
      await choose(tester, one, Graph.year, Audience.anyone);
      await choose(tester, one, Graph.year, Audience.nobody);
      service.offline = false;
      await tester.runAsync(one.flush);
      expect((whoSees('year'), whoSees('week')), ('nobody', 'friends'));
      expect(shownDropped(one), isNull);
      one.dispose();
    });

    Future<String?> refusal(WidgetTester tester, Online on, Shown Function(Shown) change) =>
        tester.runAsync<String?>(() async {
          try {
            await chooseShown(on, change, now);
          } on Problem catch (p) {
            return p.code;
          }
          return null;
        });

    testWidgets('after a sign-in, what another phone sent is not replaced until the person agrees', (tester) async {
      // Anu's year and week, from her own phone. This one holds someone else's training.
      final theirs = {'weeks': '${'-' * 40}333333333333', 'to': '2026-12-21'};
      server = {
        ...nothing(),
        'n': 5,
        'year': {'for': 'friends', 'data': theirs},
        'lift': {'for': 'friends'},
        'week': {'for': 'friends'},
      };
      final one = await phone(tester);
      await trained(tester);
      await tester.runAsync(() => refreshShown(one, now));
      expect(puts(), isEmpty);
      expect(await refusal(tester, one, (s) => s.withAudience(Graph.year, Audience.anyone)), 'ask_first');
      expect(await refusal(tester, one, (s) => s.withAudience(Graph.lift, Audience.anyone)), 'ask_first');
      expect(await refusal(tester, one, (s) => s.withExercise('barbell-squat')), 'ask_first');
      expect(puts(), isEmpty);
      await tester.runAsync(() => agreeToShow(one, false));
      await tester.runAsync(() => refreshShown(one, DateTime(2027, 1, 4)));
      expect(puts(), isEmpty);
      expect((server['year'] as Map)['data'], theirs);
      // Taking away needs no yes.
      await choose(tester, one, Graph.week, Audience.nobody);
      expect(bodies().single, {
        'n': 6,
        'week': {'for': 'nobody'},
      });
      await tester.runAsync(() => agreeToShow(one, true));
      await tester.runAsync(() => refreshShown(one, DateTime(2027, 1, 4)));
      expect((server['year'] as Map)['data'], isNot(theirs));
    });

    testWidgets('signing out forgets the yes', (tester) async {
      final one = await phone(tester);
      await trained(tester);
      await choose(tester, one, Graph.year, Audience.friends);
      expect(mustAgree(one), isFalse);
      service.answers['DELETE /v1/sessions/current'] = null;
      await tester.runAsync(one.signOut);
      final again = await phone(tester);
      await tester.runAsync(() => loadShown(again));
      expect(mustAgree(again), isTrue);
    });

    Map<String, dynamic>? liftSent() => ((server['lift'] as Map)['data'] as Map?)?.cast<String, dynamic>();

    Future<void> squatThenDeadlift(WidgetTester tester) => tester.core(() async {
      await lifted(DateTime(2026, 11, 3, 18), exercise: 'barbell-squat', grams: 60000);
      await lifted(DateTime(2026, 12, 8, 18), exercise: 'barbell-squat', grams: 75000);
    });

    testWidgets('the exercise shown is never switched by itself', (tester) async {
      final one = await phone(tester);
      await squatThenDeadlift(tester);
      await choose(tester, one, Graph.lift, Audience.friends);
      expect(liftSent()!['exercise'], 'barbell-squat');
      // Another is done more often from now on.
      await tester.core(() async {
        for (final day in [7, 14, 21]) {
          await lifted(DateTime(2026, 10, day, 18), exercise: 'barbell-deadlift', grams: 90000);
          await lifted(DateTime(2026, 11, day, 18), exercise: 'barbell-deadlift', grams: 95000);
        }
      });
      await tester.runAsync(() => refreshShown(one, DateTime(2027, 1, 4)));
      expect(liftSent()!['exercise'], 'barbell-squat');
      // Hidden and shown again, it is still the one.
      await choose(tester, one, Graph.lift, Audience.nobody);
      await choose(tester, one, Graph.lift, Audience.friends);
      expect(liftSent()!['exercise'], 'barbell-squat');
    });

    testWidgets('an exercise chosen while nobody sees it is the one shown later', (tester) async {
      final one = await phone(tester);
      await squatThenDeadlift(tester);
      await tester.core(() async {
        await lifted(DateTime(2026, 11, 10, 18), exercise: 'barbell-deadlift', grams: 90000);
        await lifted(DateTime(2026, 12, 15, 18), exercise: 'barbell-deadlift', grams: 95000);
      });
      await tester.runAsync(() => chooseShown(one, (s) => s.withExercise('barbell-deadlift'), now));
      expect(puts(), isEmpty);
      await choose(tester, one, Graph.lift, Audience.friends);
      expect(liftSent()!['exercise'], 'barbell-deadlift');
    });

    testWidgets('an exercise that cannot be drawn sends no numbers, and no other takes its place', (tester) async {
      final one = await phone(tester);
      await squatThenDeadlift(tester);
      await tester.runAsync(() => chooseShown(one, (s) => s.withExercise('barbell-deadlift'), now));
      await choose(tester, one, Graph.lift, Audience.friends);
      expect(whoSees('lift'), 'friends');
      expect(liftSent(), isNull);
      await tester.runAsync(() => refreshShown(one, DateTime(2027, 1, 4)));
      expect(liftSent(), isNull);
      expect(chosenExercise(one), 'barbell-deadlift');
    });

    testWidgets('a phone that lost against another sends again in a new week, without what was dropped', (
      tester,
    ) async {
      final one = await phone(tester);
      await trained(tester);
      await choose(tester, one, Graph.year, Audience.friends);
      // Two send at once: the other's arrives between this one's question and its sending.
      service.answers['PUT /v1/me/shown'] = (Asked a) {
        server = {
          ...server,
          'n': (server['n'] as int) + 1,
          'year': {'for': 'friends'},
        };
        return server = _merged(server, (a.body! as Map).cast<String, dynamic>());
      };
      await choose(tester, one, Graph.week, Audience.friends);
      expect(whoSees('week'), 'nobody');
      expect(shownDropped(one), isNotNull);
      service.answers['PUT /v1/me/shown'] = (Asked a) =>
          server = _merged(server, (a.body! as Map).cast<String, dynamic>());
      final sent = puts().length;
      await tester.runAsync(() => refreshShown(one, now));
      expect(puts().length, sent, reason: 'not in the same week');
      await tester.runAsync(() => refreshShown(one, DateTime(2027, 1, 4)));
      expect(puts().length, sent + 1);
      expect((whoSees('year'), whoSees('week')), ('friends', 'nobody'));
      expect((server['year'] as Map)['data'], isNotNull);
    });

    testWidgets('a phone installed anew asks what is chosen before it sends anything', (tester) async {
      final one = await phone(tester);
      await tester.core(() => lifted(DateTime(2026, 12, 22, 18)));
      await choose(tester, one, Graph.year, Audience.friends);
      service.asked.clear();
      final again = await phone(tester);
      service.offline = true;
      await tester.runAsync(() => refreshShown(again, now));
      final refused = await tester.runAsync(() async {
        try {
          await chooseShown(again, (s) => s.withAudience(Graph.year, Audience.nobody), now);
        } on Problem catch (p) {
          return p.code;
        }
        return null;
      });
      expect(refused, 'offline');
      expect(puts(), isEmpty);
      service.offline = false;
      await tester.runAsync(() => refreshShown(again, now));
      expect(service.requests.first, 'GET /v1/me/shown');
      expect(whoSeesTheYear(), 'friends');
    });

    testWidgets('a service that does not know this yet is not taken as saved', (tester) async {
      final one = await phone(tester);
      service.answers['GET /v1/me/shown'] = FakeService.error(404, 'not_found');
      final refused = await tester.runAsync(() async {
        try {
          await chooseShown(one, (s) => s.withAudience(Graph.year, Audience.friends), now);
        } on Problem catch (p) {
          return p.code;
        }
        return null;
      });
      expect(refused, 'not_found');
      expect(cachedShown(one), isNull);
    });
  });

  group('sending', () {
    late FakeService service;
    late Online part;
    Map<String, Object?> server = {};

    Map<String, Object?> nothing() => {
      'n': 0,
      'year': {'for': 'nobody'},
      'lift': {'for': 'nobody'},
      'week': {'for': 'nobody'},
      'may_name': false,
    };

    Future<void> start(WidgetTester tester, {String account = FakeService.myId}) async {
      server = nothing();
      service = FakeService()
        ..answers['GET /v1/me/shown'] = ((Asked _) => server)
        ..answers['PUT /v1/me/shown'] = (Asked asked) =>
            server = {...server, ...(asked.body! as Map).cast<String, Object?>()};
      final vault = FakeVault()..text = jsonEncode({'token': 't', 'account': account, 'adult': true});
      part = Online(
        Uri.parse('https://example.com'),
        google: FakeGoogle(),
        vault: vault,
        send: service.send,
        now: () => now,
      );
      await tester.runAsync(part.load);
    }

    List<Map<String, dynamic>> sent() => [
      for (final a in service.asked)
        if (a.method == 'PUT') (a.body! as Map).cast<String, dynamic>(),
    ];

    Future<void> train() async {
      for (final at in [DateTime(2026, 11, 3, 18), DateTime(2026, 12, 22, 18), DateTime(2026, 12, 29, 18)]) {
        await lifted(at);
      }
    }

    testWidgets('nothing is sent while everything says nobody', (tester) async {
      await start(tester);
      await tester.core(train);
      await tester.runAsync(() => refreshShown(part, now));
      await tester.runAsync(() => refreshShown(part, now));
      expect(service.requests, ['GET /v1/me/shown']);
    });

    testWidgets('choosing sends it, once; a week later it is sent again, not after each workout', (tester) async {
      await start(tester);
      await tester.core(train);
      await tester.runAsync(() => chooseShown(part, (s) => s.withAudience(Graph.year, Audience.friends), now));
      expect(sent(), hasLength(1));
      expect(sent().single['year'], {
        'for': 'friends',
        'data': {'weeks': '${'-' * 44}10000001', 'to': '2026-12-21'},
      });
      // Only what was chosen goes: a part left out stays as it is.
      expect(sent().single.keys, ['n', 'year']);
      expect(sent().single['n'], greaterThan(0));

      await tester.core(() => finished('Extra', DateTime(2026, 12, 30, 7)));
      await tester.runAsync(() => refreshShown(part, now));
      expect(sent(), hasLength(1), reason: 'the week still runs');

      await tester.runAsync(() => refreshShown(part, DateTime(2027, 1, 4, 9)));
      expect(sent(), hasLength(2));
      expect((sent().last['year'] as Map)['data'], {'weeks': '${'-' * 43}100000012', 'to': '2026-12-28'});
      await tester.runAsync(() => refreshShown(part, DateTime(2027, 1, 4, 10)));
      expect(sent(), hasLength(2));
    });

    testWidgets('nobody deletes at once, and offline it goes before all else when online', (tester) async {
      await start(tester);
      await tester.core(train);
      await tester.runAsync(() => chooseShown(part, (s) => s.withAudience(Graph.year, Audience.anyone), now));
      final before = sent().single['n'] as int;
      service.offline = true;
      final result = await tester.runAsync(
        () => chooseShown(part, (s) => s.withAudience(Graph.year, Audience.nobody), now),
      );
      expect(result, Sent.later);
      expect(waitingShown(part).less, {'year'});
      expect(cachedShown(part)!.of(Graph.year), Audience.nobody);
      service.offline = false;
      await tester.runAsync(part.flush);
      // Above what this phone knows, so it counts, and below whatever another phone said since.
      expect(sent().last, {
        'n': before + 1,
        'year': {'for': 'nobody'},
      });
      expect(waitingShown(part).less, isEmpty);
      part.dispose();
    });

    testWidgets('another phone’s choice is kept, and a phone without history takes nothing away', (tester) async {
      await start(tester);
      server = {
        ...nothing(),
        'n': 5,
        'year': {
          'for': 'friends',
          'data': {'weeks': '${'-' * 51}3', 'to': '2026-12-21'},
        },
        'may_name': true,
      };
      await tester.runAsync(() => refreshShown(part, now));
      expect(sent(), isEmpty);
    });

    testWidgets('what one account chose is not there for the next', (tester) async {
      await start(tester);
      await tester.core(train);
      await tester.runAsync(() => chooseShown(part, (s) => s.withAudience(Graph.year, Audience.anyone), now));
      expect(cachedShown(part)!.who[Graph.year], Audience.anyone);
      service.answers['DELETE /v1/sessions/current'] = null;
      await tester.runAsync(part.signOut);
      expect(cachedShown(part), isNull);
      expect(part.kept, isEmpty);
    });

    testWidgets('someone under 18 is not asked about', (tester) async {
      await start(tester);
      final vault = FakeVault()..text = jsonEncode({'token': 't', 'account': FakeService.myId, 'adult': false});
      part = Online(
        Uri.parse('https://example.com'),
        google: FakeGoogle(),
        vault: vault,
        send: service.send,
        now: () => now,
      );
      await tester.runAsync(part.load);
      await tester.runAsync(() => refreshShown(part, now));
      expect(service.asked, isEmpty);
    });
  });

  test('the year as another sees it moves along, and shows this week only from the week', () {
    final year = {'weeks': '${'-' * 49}103', 'to': '2026-12-21'};
    final seen = yearSeen(year, null, now)!;
    expect((seen.count, seen.current, seen.weeks[seen.current], seen.end), (4, 2, 3, 'Last week'));
    final week = {
      'of': '2026-12-28',
      'days': [
        {'name': 'Upper', 'done': 1},
        null,
        {'name': 'Core', 'done': 1},
        null,
        null,
        null,
        null,
      ],
    };
    final with_ = yearSeen(year, week, now)!;
    expect((with_.count, with_.weeks[with_.current], with_.end), (6, 2, 'Now'));
    // An old week is not this one.
    expect(yearSeen(year, week, DateTime(2027, 1, 6))!.count, 4);
    // Weeks after the last one sent are empty, and after 52 nothing is left.
    final later = yearSeen(year, null, DateTime(2027, 1, 13))!;
    expect(later.weeks[later.current], 0);
    expect(yearSeen(year, null, DateTime(2027, 12, 29)), isNull);
  });

  test('what a screen reader hears of each graph', () {
    expect(
      liftSays('Barbell deadlift', {
        'exercise': 'barbell-deadlift',
        'reps': 5,
        'from': '2026-01',
        'weights': [90000, null, 140000],
      }, DateTime(2026, 3, 15)),
      'Barbell deadlift, from 90 kilograms in January to 140 kilograms now.',
    );
    // Weight put on top of one's own has its plus.
    expect(
      liftSays(
        'Pull-up',
        {
          'exercise': 'pull-up',
          'reps': 5,
          'from': '2026-01',
          'weights': [5000, null, 10000],
        },
        DateTime(2026, 3, 15),
        added: true,
      ),
      'Pull-up, from plus 5 kilograms in January to plus 10 kilograms now.',
    );
    expect(
      weekSays({
        'of': '2026-12-28',
        'days': [
          {'name': 'Legs', 'done': 1},
          {'name': 'Back', 'done': 1},
          {'name': 'Upper body', 'done': 1},
          null,
          {'name': 'Core', 'done': 0},
          null,
          null,
        ],
      }, DateTime(2026, 12, 30)),
      'This week: Monday, Tuesday and Wednesday done, Friday planned. Upper body today, done.',
    );
    expect(dayOf(now.millisecondsSinceEpoch), DateTime(2026, 12, 30));
  });

  // The table of service/README.md, row for row: a part for friends, and a part for anyone.
  test('who may see a part is as the service says, for every row of its table', () {
    const rows = {
      // The person. Also what nobody else sees is theirs to see.
      Viewer.me: (true, true, true),
      // A friend: each follows the other, both 18 or older.
      Viewer.friend: (false, true, true),
      // Another signed-in adult, also a follower or one followed.
      Viewer.adult: (false, false, true),
      // Under 18, or signed out.
      Viewer.underOrOut: (false, false, false),
      // Either has blocked the other: not even the profile.
      Viewer.blocked: (false, false, false),
    };
    expect(rows.keys, Viewer.values);
    for (final MapEntry(:key, :value) in rows.entries) {
      expect(
        (maySee(key, Audience.nobody), maySee(key, Audience.friends), maySee(key, Audience.anyone)),
        value,
        reason: key.name,
      );
    }
  });
}
