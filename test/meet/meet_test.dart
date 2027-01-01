// Planned workouts on the phone: what is asked and when, what waits without internet, what is laid over
// a date, and which alerts are set.
import 'package:fit_app/meet/meet.dart';
import 'package:fit_app/online/api.dart' show Problem;
import 'package:flutter_test/flutter_test.dart';

import '../library_support.dart';
import '../live_support.dart' show useLiveModel;
import '../online/fake.dart';
import '../support.dart' show RealStoreTester;

const _me = FakeService.myId;
const _anu = 'b1000000000000000000000000000000';
const _id = 'c1000000000000000000000000000000';

class _Alerts implements MeetAlerts {
  @override
  Future<void> clear() async {}
  var wanted = <MeetAlert>[];

  @override
  Future<void> set(List<MeetAlert> alerts) async => wanted = alerts;

  @override
  Future<void> ask() async {}
}

void main() {
  useLiveModel();
  // A Wednesday at 12:00.
  var now = DateTime(2026, 12, 30, 12);
  final saturday = DateTime(2027, 1, 2, 18, 30);
  int ms(DateTime t) => t.millisecondsSinceEpoch;

  Map<String, Object?> meet({
    String id = _id,
    String host = _anu,
    String answer = 'yes',
    List<DateTime>? starts,
    int version = 1,
    bool every = false,
    List<int> skipped = const [],
  }) => {
    'id': id,
    'host': {'id': host, 'name': host == _me ? 'Me' : 'Anu Kurian', 'handle': null},
    'starts': [
      for (final s in starts ?? [saturday]) [ms(s), s.timeZoneOffset.inMinutes],
    ],
    'last_start': ms((starts ?? [saturday]).lastOrNull ?? saturday),
    'every': every,
    'version': version,
    'plan_version': 1,
    'title': 'Legs',
    'people': [
      if (host != _me)
        {'id': _me, 'name': 'Me', 'handle': null, 'answer': answer, if (skipped.isNotEmpty) 'skipped': skipped},
      {'id': host == _me ? _anu : 'b2', 'name': 'Vishnu Menon', 'handle': null, 'answer': 'yes'},
    ],
  };
  Map<String, Object?> inbox(List<Object> meets, {bool more = false, DateTime? at}) => {
    'now': ms(at ?? now),
    'meets': meets,
    'more': more,
  };

  late FakeService service;
  late _Alerts alerts;

  Future<Meets> phone(WidgetTester tester, {bool adult = true, List<Object>? meets}) async {
    now = DateTime(2026, 12, 30, 12);
    service = FakeService()..answers['GET /v1/me/inbox'] = inbox(meets ?? [meet()]);
    alerts = _Alerts();
    final part = await signedIn(service, adult: adult);
    final made = Meets(part, alerts: alerts, now: () => now);
    addTearDown(() {
      made.dispose();
      part.dispose();
    });
    await tester.core(made.sync);
    return made;
  }

  int asked() => service.requests.where((r) => r == 'GET /v1/me/inbox').length;

  testWidgets('one that is answered yes stands on its date; one not answered does not', (tester) async {
    final meets = await phone(tester);
    expect([for (final m in meets.on(saturday)) m.title], ['Legs']);
    expect(meets.on(now), isEmpty);
    service.answers['GET /v1/me/inbox'] = inbox([meet(answer: 'seen', version: 2)]);
    await tester.core(() => meets.sync(force: true));
    expect(meets.on(saturday), isEmpty);
    expect(meets.all.single.title, 'Legs');
  });

  testWidgets('asked at most every 15 minutes, and never without an adult’s account', (tester) async {
    final meets = await phone(tester);
    now = now.add(const Duration(minutes: 14));
    await tester.core(meets.sync);
    expect(asked(), 1);
    now = now.add(const Duration(minutes: 2));
    await tester.core(meets.sync);
    expect(asked(), 2);
    await phone(tester, adult: false);
    expect(asked(), 0);
  });

  testWidgets('a service that does not know them is said so, and nothing is kept', (tester) async {
    final meets = await phone(tester);
    service.answers.remove('GET /v1/me/inbox');
    await tester.core(() => meets.sync(force: true));
    expect(meets.unavailable, true);
  });

  testWidgets('one that is missing with a date ahead was cancelled, said once; not when there are more', (
    tester,
  ) async {
    final meets = await phone(tester);
    service.answers['GET /v1/me/inbox'] = inbox([], more: true);
    await tester.core(() => meets.sync(force: true));
    expect(meets.all.single.cancelled, false);
    service.answers['GET /v1/me/inbox'] = inbox([]);
    await tester.core(() => meets.sync(force: true));
    expect(meets.all.single.cancelled, true);
    expect(meets.on(saturday), isEmpty);
    expect(alerts.wanted, isEmpty);
    await tester.core(() => meets.forget(_id));
    expect(meets.all, isEmpty);
  });

  testWidgets('a date is dropped only 6 hours after it, by the service’s clock', (tester) async {
    final meets = await phone(tester);
    service.answers['GET /v1/me/inbox'] = inbox([meet()], at: saturday.add(const Duration(hours: 5)));
    await tester.core(() => meets.sync(force: true));
    expect(meets.all, hasLength(1));
    service.answers['GET /v1/me/inbox'] = inbox([meet()], at: saturday.add(const Duration(hours: 7)));
    await tester.core(() => meets.sync(force: true));
    expect(meets.all, isEmpty);
  });

  testWidgets('answered without internet: shown at once, sent later, and not undone by what is read', (tester) async {
    final meets = await phone(tester, meets: [meet(answer: 'seen')]);
    service.offline = true;
    await tester.core(() => meets.answer(meets.all.single, yes: true));
    expect(meets.on(saturday), hasLength(1));
    expect(alerts.wanted, hasLength(1));
    service.offline = false;
    // The send fails once more; what the service still says must not put the question back.
    service.answers['PUT /v1/meets/$_id/answer'] = FakeService.error(503, 'internal');
    await tester.core(() => meets.sync(force: true));
    expect(meets.on(saturday), hasLength(1));
  });

  testWidgets('refused as changed: said in words with the new time, and the truth is shown', (tester) async {
    final meets = await phone(tester, meets: [meet(answer: 'seen')]);
    service.offline = true;
    await tester.core(() => meets.answer(meets.all.single, yes: true));
    service.offline = false;
    service.answers['PUT /v1/meets/$_id/answer'] = FakeService.error(409, 'changed');
    service.answers['GET /v1/me/inbox'] = inbox([
      meet(answer: 'new', version: 2, starts: [saturday.add(const Duration(hours: 1))]),
    ]);
    await tester.core(() => meets.sync(force: true));
    expect(meets.notice, 'Anu Kurian changed Legs. It is now Saturday at 19:30.');
    expect(meets.on(saturday), isEmpty);
  });

  testWidgets('cancelling goes before what else waits, and gives the day back', (tester) async {
    final meets = await phone(tester, meets: [meet(host: _me)]);
    expect(meets.on(saturday), hasLength(1));
    service.offline = true;
    await tester.core(() => meets.online.change('Follow', 'PUT', '/v1/follows/$_anu'));
    await tester.core(() => meets.cancel(meets.all.single));
    expect(meets.on(saturday), isEmpty);
    expect(alerts.wanted, isEmpty);
    service.offline = false;
    service.answers['DELETE /v1/meets/$_id'] = (204, null);
    service.answers['PUT /v1/follows/$_anu'] = (204, null);
    service.asked.clear();
    await tester.core(meets.online.flush);
    expect(service.requests.first, 'DELETE /v1/meets/$_id');
  });

  testWidgets('cancelling one date asks the service for that date', (tester) async {
    final next = saturday.add(const Duration(days: 7));
    final meets = await phone(
      tester,
      meets: [
        meet(host: _me, every: true, starts: [saturday, next]),
      ],
    );
    service.answers['DELETE /v1/meets/$_id'] = (204, null);
    await tester.core(() => meets.cancel(meets.all.single, start: ms(saturday)));
    final sent = service.asked.singleWhere((a) => a.method == 'DELETE');
    expect(sent.path, '/v1/meets/$_id');
    expect(sent.query, {'start': '${ms(saturday)}'});
  });

  testWidgets('a date cancelled without internet is sent after the planning, not before it', (tester) async {
    final next = saturday.add(const Duration(days: 7));
    final meets = await phone(tester, meets: []);
    service.offline = true;
    await tester.core(
      () => meets.plan(
        id: _id,
        file: {'title': 'Legs'},
        title: 'Legs',
        starts: [saturday, next],
        every: true,
        people: [],
        myName: 'Me',
      ),
    );
    await tester.core(() => meets.cancel(meets.all.single, start: ms(saturday)));
    service.offline = false;
    service.answers['PUT /v1/meets/$_id'] = meet(host: _me);
    service.answers['DELETE /v1/meets/$_id'] = (204, null);
    service.asked.clear();
    await tester.core(meets.online.flush);
    expect([for (final a in service.asked) a.method], ['PUT', 'DELETE']);
    // Cancelling the whole of it leaves nothing to say about one date.
    service.offline = true;
    await tester.core(() => meets.cancel(meets.all.single, start: ms(next)));
    await tester.core(() => meets.cancel(meets.all.single));
    service.offline = false;
    service.asked.clear();
    await tester.core(meets.online.flush);
    expect([for (final a in service.asked) '${a.method} ${a.query}'], ['DELETE {}']);
  });

  testWidgets('two changes of the workout without internet each say which one they change', (tester) async {
    final meets = await phone(tester, meets: [meet(host: _me)]);
    Map<String, dynamic> file(int reps) => {'title': 'Legs', 'reps': reps};
    // As the service writes it: the same, in any order.
    service.answers['GET /v1/meets/$_id'] = {
      ...meet(host: _me),
      'plan': {'reps': 8, 'title': 'Legs'},
    };
    await tester.core(() => meets.open(meets.all.single));
    service.offline = true;
    Future<void> change(int reps) => tester.core(
      () => meets.plan(
        was: meets.all.single,
        file: file(reps),
        title: 'Legs',
        starts: [saturday],
        every: false,
        people: [],
        myName: 'Me',
      ),
    );
    await change(8);
    await change(10);
    await change(12);
    service.offline = false;
    service.answers['PUT /v1/meets/$_id'] = meet(host: _me);
    service.asked.clear();
    await tester.core(meets.online.flush);
    expect([for (final a in service.asked) (a.body! as Map)['plan_version']], [1, 1, 2]);
  });

  testWidgets('a sign-in the service ends leaves no alert waiting', (tester) async {
    final meets = await phone(tester);
    expect(alerts.wanted, hasLength(1));
    service.answers['GET /v1/me/friends'] = FakeService.error(401, 'signed_out');
    await tester.core(() => meets.online.ask((api) => api.friends()).then((_) {}, onError: (_) {}));
    await tester.answer();
    expect(alerts.wanted, isEmpty);
    // And so for an app opened after the sign-in ended.
    alerts.wanted = [(id: 1, at: 1, title: '', body: '')];
    await tester.core(meets.sync);
    expect(alerts.wanted, isEmpty);
  });

  testWidgets('one hour before, with names; not for one asked less than an hour before; off by setting', (
    tester,
  ) async {
    final soon = DateTime(2026, 12, 30, 12, 40);
    final meets = await phone(
      tester,
      meets: [
        meet(),
        meet(id: 'c2', starts: [soon]),
      ],
    );
    expect(alerts.wanted.single.at, ms(saturday.subtract(const Duration(hours: 1))));
    expect(alerts.wanted.single.title, 'Legs at 18:30');
    expect(alerts.wanted.single.body, 'With Anu and Vishnu.');
    await tester.core(() => meets.setAlerts(false));
    expect(alerts.wanted, isEmpty);
    await tester.core(() => meets.setAlerts(true));
    expect(alerts.wanted, hasLength(1));
  });

  testWidgets('the alert moves with a new time and goes with cancelling, and there is never a second', (tester) async {
    final meets = await phone(tester);
    final first = alerts.wanted.single;
    final later = saturday.add(const Duration(hours: 1));
    service.answers['GET /v1/me/inbox'] = inbox([
      meet(version: 2, starts: [later]),
    ]);
    await tester.core(() => meets.sync(force: true));
    expect(alerts.wanted.single.at, ms(later.subtract(const Duration(hours: 1))));
    expect(alerts.wanted.single.id, isNot(first.id));
    service.answers['GET /v1/me/inbox'] = inbox([]);
    await tester.core(() => meets.sync(force: true));
    expect(alerts.wanted, isEmpty);
    expect(meets.all.single.cancelled, true);
  });

  testWidgets('a date of a weekly one that is skipped is not on the day and has no alert', (tester) async {
    final next = saturday.add(const Duration(days: 7));
    final meets = await phone(
      tester,
      meets: [
        meet(every: true, starts: [saturday, next], skipped: [ms(saturday)]),
      ],
    );
    expect(meets.on(saturday), isEmpty);
    expect(meets.on(next), hasLength(1));
    expect(alerts.wanted.single.at, ms(next.subtract(const Duration(hours: 1))));
  });

  testWidgets('a new workout or a new time by the host is said, with the old time', (tester) async {
    final meets = await phone(tester);
    service.answers['GET /v1/me/inbox'] = inbox([meet()..['plan_version'] = 2]);
    await tester.core(() => meets.sync(force: true));
    expect(meets.notice, 'Anu changed the workout.');
    meets.read();
    final later = saturday.add(const Duration(hours: 1));
    service.answers['GET /v1/me/inbox'] = inbox([
      meet(answer: 'new', version: 2, starts: [later])..['plan_version'] = 2,
    ]);
    await tester.core(() => meets.sync(force: true));
    expect(meets.notice, 'Anu moved Legs to Saturday at 19:30.');
  });

  testWidgets('one date of a weekly one is moved alone, and a skip goes with it', (tester) async {
    final later = [for (var i = 0; i < 3; i++) saturday.add(Duration(days: 7 * i))];
    final part = await phone(
      tester,
      meets: [meet(host: _me, starts: later, every: true)..['plan'] = null],
    );
    service.answers['GET /v1/meets/$_id'] = {
      ...meet(host: _me, starts: later, every: true),
      'plan': {'title': 'Legs'},
    };
    service.offline = true;
    final to = later[0].add(const Duration(days: 1));
    // Without the workout on the phone, nothing is half done.
    await tester.core(() async {
      await expectLater(part.move(part.byId(_id)!, ms(later[0]), to), throwsA(isA<Problem>()));
    });
    service.offline = false;
    await tester.core(() => part.open(part.byId(_id)!));
    service.offline = true;
    await tester.core(() => part.move(part.byId(_id)!, ms(later[0]), to));
    final shown = part.byId(_id)!;
    expect(shown.starts, [ms(to), ms(later[1]), ms(later[2])]);
    expect([shown.version, shown.planVersion], [1, 2]);
    expect(shown.people.single.answer, 'yes');
    expect(alerts.wanted.map((a) => a.at), contains(ms(to) - alertBefore.inMilliseconds));
    service.offline = false;
    service.answers['PUT /v1/meets/$_id'] = {...shown.json};
    await tester.core(() => part.online.flush());
    final sent = service.asked.lastWhere((a) => a.method == 'PUT').body! as Map;
    expect([sent['moving'], sent['version'], sent['plan_version'], sent['every']], [ms(later[0]), 1, 1, true]);
  });

  testWidgets('who was asked is told that one date moved, not that it was cancelled', (tester) async {
    final later = [for (var i = 0; i < 3; i++) saturday.add(Duration(days: 7 * i))];
    final part = await phone(tester, meets: [meet(starts: later, every: true)]);
    final to = later[0].add(const Duration(days: 1));
    service.answers['GET /v1/me/inbox'] = inbox([
      meet(starts: [to, later[1], later[2]], every: true)..['plan_version'] = 2,
    ]);
    await tester.core(() => part.sync(force: true));
    expect(part.notice, 'Anu moved Legs from Saturday at 18:30 to Sunday at 18:30.');
  });

  test('every week is at the time most dates have, not at that of one moved', () {
    final later = [for (var i = 0; i < 3; i++) saturday.add(Duration(days: 7 * i))];
    Meet of(List<DateTime> starts) => Meet(meet(starts: starts, every: true));
    expect(of([later[0].add(const Duration(days: 1)), later[1], later[2]]).usual, ms(later[2]));
    expect(of([later[0].add(const Duration(hours: 1)), later[1]]).usual, ms(later[1]));
  });

  testWidgets('signing out leaves nothing of them', (tester) async {
    final meets = await phone(tester);
    await tester.core(meets.online.signOut);
    expect(meets.all, isEmpty);
    expect(alerts.wanted, isEmpty);
  });

  test('a time is said for the day, and every week keeps the wall clock', () {
    final at = DateTime(2026, 12, 30, 12);
    expect(whenWords(ms(DateTime(2026, 12, 30, 18, 30)), at), 'today at 18:30');
    expect(whenWords(ms(DateTime(2026, 12, 31, 8)), at), 'tomorrow at 08:00');
    expect(whenWords(ms(saturday), at), 'Saturday at 18:30');
    expect(whenWords(ms(DateTime(2027, 1, 16, 18, 30)), at), 'Saturday 16 January 2027 at 18:30');
    final weeks = weeklyFrom(DateTime(2027, 3, 20, 18, 30));
    expect(weeks, hasLength(8));
    expect({for (final d in weeks) (d.weekday, d.hour, d.minute)}, {(DateTime.saturday, 18, 30)});
  });
}
