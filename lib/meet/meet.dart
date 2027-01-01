/// Planned workouts, "meet" in code and never on a screen: what this phone keeps of them, what it asks
/// and sends, what is laid over a date, and which alerts it wants. A day of one's own plan is never
/// written: cancelling, or a new time not yet answered, gives it back as it was.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/ui/dates.dart';
import 'package:flutter/foundation.dart';

/// Null in a build without the online part.
Meets? meets;

/// The service is asked this often at most, but for after one's own changes.
const _askEvery = Duration(minutes: 15);

/// A date is kept this long after it, so that who is late still finds it.
const _keptAfter = Duration(hours: 6);

/// So many dates ahead a weekly one of one's own is kept at.
const _weeks = 8;

/// The alert comes this long before.
const alertBefore = Duration(hours: 1);

const _asked = 'meetsAsked', _quiet = 'meetsQuiet', _unread = 'meetsNotice';

/// Someone asked, their answer, and the dates of a weekly one they skip.
typedef Asked = ({Person person, String answer, List<int> skipped});

/// An alert to set: [id] stays the same for one date of one workout, so there are never two.
typedef MeetAlert = ({int id, int at, String title, String body});

abstract class MeetAlerts {
  /// Exactly these are to be waiting; any other of a planned workout goes.
  Future<void> set(List<MeetAlert> alerts);

  /// Takes away those already shown: they name people, and whoever they were for has left.
  Future<void> clear();

  /// Has Android ask whether the app may post them. It asks a couple of times only.
  Future<void> ask();
}

String firstName(Person person) => person.name.isEmpty ? 'Someone' : person.name.split(' ').first;

/// "Anu and Vishnu", "Anu, Vishnu and Dev".
String namesOf(List<String> names) =>
    names.length < 2 ? names.join() : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';

/// "today at 18:30", "Saturday at 18:30", further off with the date; from the phone's own clock and calendar.
String whenWords(int ms, DateTime now) {
  final day = dayOf(ms);
  final ahead = DateTime.utc(
    day.year,
    day.month,
    day.day,
  ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  final said = switch (ahead) {
    0 => 'today',
    1 => 'tomorrow',
    > 1 && < 7 => weekdayNames[day.weekday - 1],
    _ => fullDay(day, now),
  };
  return '$said at ${timeOfDayText(ms)}';
}

/// [first] and the same time of day in the weeks after it, whatever the clocks do in between.
List<DateTime> weeklyFrom(DateTime first, [int count = _weeks]) => [
  for (var i = 0; i < count; i++) DateTime(first.year, first.month, first.day + 7 * i, first.hour, first.minute),
];

/// One date as the service takes it.
List<int> dateOf(DateTime at) => [at.millisecondsSinceEpoch, at.timeZoneOffset.inMinutes];

String newId() {
  final random = Random.secure();
  return List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

/// Whether two decoded files say the same, in whatever order.
bool _sameJson(Object? a, Object? b) => switch ((a, b)) {
  (final Map x, final Map y) => x.length == y.length && x.keys.every((k) => y.containsKey(k) && _sameJson(x[k], y[k])),
  (final List x, final List y) => x.length == y.length && x.indexed.every((e) => _sameJson(e.$2, y[e.$1])),
  _ => a == b,
};

/// One as the service gave it, and with what this phone has said about it since.
class Meet {
  Meet(this.json);
  final Map<String, dynamic> json;

  String get id => json['id'] as String;
  String get title => json['title'] as String;
  Person get host => Person.fromJson(json['host'] as Map<String, dynamic>);
  String? get code => json['code'] as String?;
  bool get every => json['every'] as bool;
  int get version => json['version'] as int;
  int get planVersion => json['plan_version'] as int;

  /// The moments, oldest first.
  List<int> get starts => [for (final d in json['starts'] as List) (d as List)[0] as int];

  /// The host's minutes ahead of UTC at the moment [at].
  int? hostOffset(int at) => [
    for (final d in json['starts'] as List)
      if ((d as List)[0] == at) d[1] as int,
  ].firstOrNull;

  /// The last of the dates whose day and time most have: what "every week" means where one date was
  /// moved. Null without dates.
  int? get usual {
    String time(int at) {
      final d = DateTime.fromMillisecondsSinceEpoch(at);
      return '${d.weekday} ${d.hour}:${d.minute}';
    }

    int? best;
    var most = 0;
    for (final at in starts) {
      final count = starts.where((s) => time(s) == time(at)).length;
      if (count >= most) (best, most) = (at, count);
    }
    return best;
  }

  /// The moment it was at, after who asked moved it.
  int? get was => json['was'] as int?;

  /// Cancelled, or one was taken out, and not yet said.
  bool get cancelled => json['cancelled'] == true;

  /// The plan file, once it was asked for and while it is still the one that counts.
  Map<String, dynamic>? get plan => json['plan_of'] == planVersion ? json['plan'] as Map<String, dynamic>? : null;

  List<Map<String, dynamic>> get _people => [for (final p in json['people'] as List) p as Map<String, dynamic>];

  /// Who is asked, the host not among them.
  List<Asked> get people => [
    for (final p in _people)
      (
        person: Person.fromJson(p),
        answer: p['answer'] as String,
        skipped: [...(p['skipped'] as List? ?? []).cast<int>()],
      ),
  ];

  bool hostedBy(String me) => host.id == me;

  /// "host", "yes", "no", or "seen" while the question stands.
  String answerOf(String me) {
    if (hostedBy(me)) return 'host';
    final mine = people.where((p) => p.person.id == me).firstOrNull?.answer;
    return mine == null || mine == 'new' ? 'seen' : mine;
  }

  /// Whether [me] is coming to the date at [at].
  bool coming(String me, int at) => switch (answerOf(me)) {
    'host' => true,
    'yes' => !(people.where((p) => p.person.id == me).firstOrNull?.skipped.contains(at) ?? false),
    _ => false,
  };

  /// The first names of those who come to the date at [at], but for [me].
  List<String> withMe(String me, int at) => [
    if (!hostedBy(me)) firstName(host),
    for (final p in people)
      if (p.person.id != me && p.answer == 'yes' && !p.skipped.contains(at)) firstName(p.person),
  ];

  /// The first names of those in the team workout of the date [at], but for [me], as last asked.
  List<String> started(String me, int at) {
    final ids = {
      for (final s in json['started'] as List? ?? const [])
        if ((s as List)[0] == at && s[1] != me) s[1] as String,
    };
    return [
      for (final person in [host, for (final p in people) p.person])
        if (ids.contains(person.id)) firstName(person),
    ];
  }

  /// The next date that is not long over.
  int? next(DateTime now) =>
      starts.where((at) => at + _keptAfter.inMilliseconds > now.millisecondsSinceEpoch).firstOrNull;

  Meet copy(Map<String, Object?> changes) => Meet({...json, ...changes});
}

class Meets extends ChangeNotifier {
  Meets(this.online, {required this.alerts, DateTime Function()? now}) : now = now ?? DateTime.now {
    online.onLeave.add(_leave);
    online.addListener(_heard);
  }

  final Online online;
  final MeetAlerts alerts;
  final DateTime Function() now;

  /// Told what the service gave, as it gave it: messages are told apart by it (lib/online/push.dart).
  Future<void> Function(String account, String inbox)? onInbox;

  List<Meet> _all = const [];
  List<Meet> get all => _all;

  /// The service is an older one, or the account may not: said where planned workouts are offered.
  bool unavailable = false;

  /// What was refused, or changed by who asked, in words, until it is read.
  String? get notice => online.kept[_unread] as String?;

  Future<void> _say(SignIn by, String words) async {
    final before = notice;
    if (before?.contains(words) ?? false) return;
    await online.keep(by, _unread, before == null ? words : '$before\n$words');
    notifyListeners();
  }

  bool get alertsOn => online.kept[_quiet] != true;

  String get me => online.accountId ?? '';

  Meet? byId(String id) => _all.where((m) => m.id == id).firstOrNull;

  /// The planned workouts that stand on the date [day]: those one is coming to.
  List<Meet> on(DateTime day) => [
    for (final m in _all)
      if (!m.cancelled && startOn(m, day) != null) m,
  ];

  /// The moment of [meet] on the date [day] that one is coming to.
  int? startOn(Meet meet, DateTime day) =>
      meet.starts.where((at) => dayOf(at) == DateTime(day.year, day.month, day.day) && meet.coming(me, at)).firstOrNull;

  // Without a name on a profile nobody can ask them to anything.
  bool get _ready => online.signedIn && online.adult && !online.nameless;

  String? _of;

  /// Another account, or none, has other ones.
  void _heard() {
    if (online.accountId == _of) return;
    if (_of != null) unawaited(_clearAlerts());
    // A sign-in the service ended takes the alerts with it.
    unawaited(load().then((_) => _setAlerts()));
  }

  Future<void> _clearAlerts() async {
    try {
      await alerts.clear();
    } on Object catch (e) {
      debugPrint('planned workouts: alerts shown: $e');
    }
  }

  Future<void> load() async {
    final account = _of = online.accountId;
    final rows = account == null ? const <String>[] : await store.meets(account: account);
    if (account != online.accountId) return;
    _all = [for (final row in rows) Meet(jsonDecode(row) as Map<String, dynamic>)]
      ..sort((a, b) => (a.starts.firstOrNull ?? 0).compareTo(b.starts.firstOrNull ?? 0));
    notifyListeners();
  }

  Future<void> _save(SignIn by, Meet meet) =>
      store.meetSave(account: by.accountId, id: meet.id, meet: jsonEncode(meet.json));

  Future<void>? _syncing;

  /// Sends what waits, then asks what is new: at most every 15 minutes, unless [force].
  Future<void> sync({bool force = false}) async {
    while (_syncing != null) {
      await _syncing;
    }
    final syncing = _syncing = _sync(force);
    try {
      await syncing;
    } finally {
      _syncing = null;
    }
  }

  Future<void> _sync(bool force) async {
    await load();
    final by = online.current;
    if (by == null || !_ready) return _setAlerts();
    final last = online.kept[_asked] as int?;
    final at = now().millisecondsSinceEpoch;
    if (!force && last != null && at >= last && at - last < _askEvery.inMilliseconds) return _setAlerts();
    await online.flush();
    final Map<String, dynamic> found;
    try {
      found = await online.ask((api) => api.request('GET', '/v1/me/inbox'));
      unavailable = false;
    } on Problem catch (p) {
      // Kept as it was: what is on the phone stays true until the service says otherwise.
      if (p.code == 'not_found') {
        unavailable = true;
        notifyListeners();
      }
      return _setAlerts();
    }
    if (!identical(by, online.current)) return;
    await online.keep(by, _asked, at);
    try {
      await onInbox?.call(by.accountId, jsonEncode(found));
    } on Object catch (e) {
      debugPrint('planned workouts: $e');
    }
    await _take(by, found);
    await load();
    await _tell(by);
    await _setAlerts();
    await _topUp(by);
  }

  /// The ids that something still waits to be sent about.
  Future<Set<String>> _waiting(SignIn by, {bool failed = false}) async => {
    for (final c in await store.outbox(account: by.accountId))
      if ((c.failed != null) == failed) ?RegExp(r'^/v1/meets/([0-9a-f]+)').firstMatch(c.path)?[1],
  };

  Future<void> _take(SignIn by, Map<String, dynamic> found) async {
    final served = found['now'] as int;
    final waiting = await _waiting(by);
    // What was refused is said in other words, once.
    final refused = await _waiting(by, failed: true);
    final here = {for (final m in _all) m.id: m};
    final given = <String>{};
    for (final json in (found['meets'] as List).cast<Map<String, dynamic>>()) {
      final id = json['id'] as String;
      given.add(id);
      // What this phone has said and not yet sent stands until it arrives.
      if (waiting.contains(id)) continue;
      final before = here[id];
      if (before != null && !refused.contains(id)) {
        if (_news(before, Meet(json), served) case final words?) await _say(by, words);
      }
      final moved = before != null && !before.hostedBy(me) && before.version != json['version'];
      await _save(
        by,
        Meet({
          ...json,
          'was': ?(moved ? before.starts.firstOrNull : before?.was),
          if (before?.json['plan'] != null) ...{'plan': before!.json['plan'], 'plan_of': before.json['plan_of']},
        }),
      );
    }
    for (final meet in here.values) {
      if (waiting.contains(meet.id)) continue;
      final ahead = meet.starts.any((s) => s > served);
      final over = !meet.every && !meet.starts.any((s) => s + _keptAfter.inMilliseconds > served);
      if (over) {
        await store.meetRemove(account: by.accountId, id: meet.id);
      } else if (!given.contains(meet.id) && found['more'] != true && !meet.cancelled) {
        ahead
            ? await _save(by, meet.copy({'cancelled': true}))
            : await store.meetRemove(account: by.accountId, id: meet.id);
      }
    }
    // A date long over is gone from those that go on.
    for (final row in await store.meets(account: by.accountId)) {
      final meet = Meet(jsonDecode(row) as Map<String, dynamic>);
      final kept = [
        for (final d in meet.json['starts'] as List)
          if (((d as List)[0] as int) + _keptAfter.inMilliseconds > served) d,
      ];
      if (kept.length == (meet.json['starts'] as List).length) continue;
      kept.isEmpty && !meet.every
          ? await store.meetRemove(account: by.accountId, id: meet.id)
          : await _save(by, meet.copy({'starts': kept}));
    }
  }

  /// What who asked has done to one that [me] was coming to, or was asked into.
  String? _news(Meet before, Meet after, int served) {
    if (after.hostedBy(me) || before.answerOf(me) == 'no') return null;
    final who = firstName(after.host);
    final at = after.next(now());
    if (before.version != after.version) {
      return at == null ? null : '$who moved ${after.title} to ${whenWords(at, now())}.';
    }
    if (before.planVersion == after.planVersion) return null;
    final left = before.starts.where((s) => !after.starts.contains(s) && s + _keptAfter.inMilliseconds > served);
    // A new date among the old ones was moved there; one added after them is only further ahead.
    final came = after.starts
        .where((s) => s > served && !before.starts.contains(s) && s < (before.starts.lastOrNull ?? 0))
        .firstOrNull;
    if (came != null && left.isNotEmpty) {
      return '$who moved ${after.title} from ${whenWords(left.first, now())} to ${whenWords(came, now())}.';
    }
    final gone = left.where((s) => s > served).firstOrNull;
    return gone == null ? '$who changed the workout.' : '$who cancelled ${after.title} on ${whenWords(gone, now())}.';
  }

  /// Says what was refused while nobody was looking, with what is true now.
  Future<void> _tell(SignIn by) async {
    final changed = Problem('changed').sentence;
    for (final c in await store.outbox(account: by.accountId)) {
      final id = RegExp(r'^/v1/meets/([0-9a-f]+)').firstMatch(c.path)?[1];
      if (id == null || c.failed == null) continue;
      await _say(by, _refused(byId(id), c.failed == changed ? null : c.failed));
      await online.dismiss(c);
    }
  }

  String _refused(Meet? meet, String? why) {
    if (meet == null) return 'This workout is not there any more.';
    if (why != null) return '${meet.title}: $why';
    final who = meet.hostedBy(me) ? 'Someone' : meet.host.name;
    final at = meet.next(now());
    return '$who changed ${meet.title}.${at == null ? '' : ' It is now ${whenWords(at, now())}.'}';
  }

  /// Queues a change and tries to send it. Throws the [Problem] the service gave at once.
  Future<Sent> _send(
    String label,
    String method,
    String path,
    Object? body,
    Future<void> Function(SignIn by) shown,
  ) async {
    final by = online.current;
    if (by == null) throw Problem('signed_out');
    final Sent sent;
    try {
      sent = await online.change(label, method, path, body: body);
    } on Problem catch (p) {
      await sync(force: true);
      if (p.code == 'changed') {
        await read();
        await _say(by, _refused(byId(path.split(RegExp('[/?]'))[3]), null));
      }
      rethrow;
    }
    // As if it had arrived: what is read afterwards says the truth.
    await shown(by);
    await load();
    await _setAlerts();
    if (sent == Sent.now) await sync(force: true);
    return sent;
  }

  /// "I'm coming" or "I can't"; with [start] one date of a weekly one. [code] for one not asked by name,
  /// with what it was looked at as.
  Future<Sent> answer(Meet meet, {required bool yes, int? start, String? code}) {
    final mine = me;
    final people = [
      for (final p in meet.json['people'] as List) {...p as Map<String, dynamic>},
    ];
    var own = people.where((p) => p['id'] == mine).firstOrNull;
    if (own == null) people.add(own = {'id': mine, 'name': '', 'handle': null, 'answer': 'seen'});
    if (start == null) {
      own['answer'] = yes ? 'yes' : 'no';
    } else {
      own['skipped'] = [...(own['skipped'] as List? ?? []).where((s) => s != start), if (!yes) start];
    }
    return _send(
      yes ? 'Coming to ${meet.title}' : 'Not coming to ${meet.title}',
      'PUT',
      '/v1/meets/${meet.id}/answer',
      {'answer': yes ? 'yes' : 'no', 'version': meet.version, 'start': ?start, 'code': ?code},
      // A first "no" by a code adds nobody.
      (by) => !yes && code != null
          ? store.meetRemove(account: by.accountId, id: meet.id)
          : _save(by, meet.copy({'people': people})),
    );
  }

  /// Makes one, or changes [was]. [people] are asked, [remove] are taken out.
  Future<Sent> plan({
    Meet? was,
    String? id,
    required Map<String, dynamic> file,
    required String title,
    required List<DateTime> starts,
    required bool every,
    required List<Person> people,
    List<String> remove = const [],
    required String myName,
    int? moving,
  }) {
    id = was?.id ?? id ?? newId();
    // A date it has already is sent as it was, also from a phone that is in another country by now.
    final had = {for (final d in was?.json['starts'] as List? ?? const []) (d as List)[0]: d};
    final dates = [for (final s in starts) had[s.millisecondsSinceEpoch] ?? dateOf(s)];
    final moved =
        moving == null && (was == null || jsonEncode(was.json['starts']) != jsonEncode(dates) || was.every != every);
    // Where one date alone went, for who skips it.
    final to = moving == null ? null : dates.map((d) => d[0]).firstWhere((s) => !had.containsKey(s));
    final added = [
      for (final p in people)
        if (was == null || !was.people.any((q) => q.person.id == p.id)) p,
    ];
    // As the service counts it: another workout is another version of it, also before it has arrived.
    final changed = was?.plan != null && !_sameJson(was!.plan, file);
    final planVersion = (was?.planVersion ?? 1) + (changed || moving != null ? 1 : 0);
    final shown = <String, Object?>{
      'id': id,
      'host': {'id': me, 'name': myName, 'handle': null},
      'code': ?was?.code,
      'starts': dates,
      'last_start': moving == null ? dates.last[0] : was!.json['last_start'],
      'every': every,
      'version': (was?.version ?? 0) + (was == null || moved ? 1 : 0),
      'plan_version': planVersion,
      'title': title,
      'people': [
        for (final p in was?.json['people'] as List? ?? const [])
          if (!remove.contains((p as Map)['id']))
            {
              ...p.cast<String, dynamic>(),
              if (moved) 'answer': 'new',
              if (p['skipped'] case final List skipped) 'skipped': [for (final s in skipped) s == moving ? to : s],
            },
        for (final p in added) {...p.json, 'answer': 'new'},
      ],
      'plan': file,
      'plan_of': planVersion,
    };
    return _send(was == null ? 'Planning $title' : 'Changing $title', 'PUT', '/v1/meets/$id', {
      'plan': file,
      'starts': dates,
      'every': every,
      'people': [for (final p in added) p.id],
      'remove': remove,
      'moving': ?moving,
      if (was != null) ...{'version': was.version, 'plan_version': was.planVersion},
    }, (by) => _save(by, Meet(shown)));
  }

  /// Moves the one date [from] of a weekly one of one's own to [to], before its last date; the others
  /// and every answer stay. Throws `offline` where the workout is not on the phone.
  Future<Sent> move(Meet meet, int from, DateTime to) async {
    final full = await open(meet);
    final file = full.plan;
    if (file == null) throw Problem('offline');
    // Another of one's phones may have moved or cancelled it meanwhile.
    if (!full.starts.contains(from)) throw Problem('changed');
    final starts = [for (final s in full.starts) s == from ? to : DateTime.fromMillisecondsSinceEpoch(s)]..sort();
    return plan(
      was: full,
      file: file,
      title: full.title,
      starts: starts,
      every: true,
      people: [for (final p in full.people) p.person],
      myName: full.host.name,
      moving: from,
    );
  }

  /// Cancels the whole of one's own, or one date of a weekly one.
  Future<Sent> cancel(Meet meet, {int? start}) {
    final dates = [
      for (final d in meet.json['starts'] as List)
        if ((d as List)[0] != start) d,
    ];
    final whole = start == null || (!meet.every && dates.isEmpty);
    return _send(
      'Cancelling ${meet.title}',
      'DELETE',
      '/v1/meets/${meet.id}${start == null ? '' : '?start=$start'}',
      null,
      (by) => whole
          ? store.meetRemove(account: by.accountId, id: meet.id)
          : _save(by, meet.copy({'starts': dates, 'plan_version': meet.planVersion + 1})),
    );
  }

  /// The one with its workout; asking also tells the host that it was opened. Without internet, what is
  /// on the phone.
  Future<Meet> open(Meet meet) async {
    final by = online.current;
    if (by == null) return meet;
    try {
      final json = await online.ask((api) => api.request('GET', '/v1/meets/${meet.id}'));
      final full = Meet({...json, 'was': ?meet.was, 'plan_of': json['plan_version']});
      if (!identical(by, online.current) || (await _waiting(by)).contains(meet.id)) return byId(meet.id) ?? full;
      await _save(by, full);
      await load();
      return full;
    } on Problem catch (p) {
      if (p.code != 'offline' && p.code != 'timeout') rethrow;
      return meet;
    }
  }

  /// What one is asked into by a code.
  Future<Meet> look(String code) async {
    final json = await online.ask((api) => api.request('POST', '/v1/meets/look', body: {'code': code}));
    return Meet({
      ...json,
      'title': ((json['plan'] as Map)['routines'] as List).first['name'],
      'people': <Object>[],
      // A preview's plan is the one there is.
      'plan_version': 0,
      'plan_of': 0,
    });
  }

  /// A cancelled one was read.
  Future<void> forget(String id) async {
    final by = online.current;
    if (by == null) return;
    await store.meetRemove(account: by.accountId, id: id);
    await load();
  }

  Future<void> read() async {
    final by = online.current;
    if (by == null) return;
    await online.keep(by, _unread, null);
    notifyListeners();
  }

  /// A weekly one of one's own gets its later dates here, worked out on this phone's calendar.
  Future<void> _topUp(SignIn by) async {
    for (final meet in _all) {
      if (!meet.every || meet.cancelled || !meet.hostedBy(me)) continue;
      final ahead = meet.starts.where((s) => s > now().millisecondsSinceEpoch).length;
      final last = meet.json['last_start'] as int;
      if (ahead > _weeks ~/ 2) continue;
      var first = DateTime.fromMillisecondsSinceEpoch(last);
      do {
        first = DateTime(first.year, first.month, first.day + 7, first.hour, first.minute);
      } while (!first.isAfter(now()));
      try {
        final full = await open(meet);
        final file = full.plan;
        if (file == null || !identical(by, online.current)) continue;
        await online.ask(
          (api) => api.request(
            'PUT',
            '/v1/meets/${meet.id}',
            writeId: newId(),
            body: {
              'plan': file,
              'starts': [...full.json['starts'] as List, for (final d in weeklyFrom(first, _weeks - ahead)) dateOf(d)],
              'every': true,
              'version': full.version,
              'plan_version': full.planVersion,
            },
          ),
        );
        await open(full);
      } on Problem {
        // The next time the app asks.
      }
    }
  }

  /// Once someone is coming, or has asked others to.
  Future<void> askToAlert() async {
    if (!alertsOn) return;
    try {
      await alerts.ask();
      await _setAlerts();
    } on Object catch (e) {
      debugPrint('planned workouts: could not ask for alerts: $e');
    }
  }

  Future<void> setAlerts(bool on) async {
    final by = online.current;
    if (by == null) return;
    await online.keep(by, _quiet, on ? null : true);
    await _setAlerts();
    notifyListeners();
  }

  Future<void> _setAlerts() async {
    final at = now().millisecondsSinceEpoch;
    final wanted = <MeetAlert>[
      if (alertsOn)
        for (final m in _all)
          if (!m.cancelled)
            for (final start in m.starts)
              if (m.coming(me, start) && start - alertBefore.inMilliseconds > at)
                (
                  id: _alertId(m.id, start),
                  at: start - alertBefore.inMilliseconds,
                  title: '${m.title} at ${timeOfDayText(start)}',
                  body: switch (m.withMe(me, start)) {
                    [] => 'Nobody else has said yes yet.',
                    final names => 'With ${namesOf(names)}.',
                  },
                ),
    ];
    try {
      await alerts.set(wanted);
    } on Object catch (e) {
      debugPrint('planned workouts: no alert: $e');
    }
  }

  /// One number for one date, the same after every start of the app; never that of the rest timer.
  static int _alertId(String id, int start) {
    var hash = 0;
    for (final unit in '$id $start'.codeUnits) {
      hash = (hash * 31 + unit) & 0x3fffffff;
    }
    return hash + 100;
  }

  Future<void> _leave() async {
    await store.meetsClear();
    _all = const [];
    try {
      await alerts.set(const []);
    } on Object catch (e) {
      debugPrint('planned workouts: alerts left: $e');
    }
    notifyListeners();
  }

  @override
  void dispose() {
    online.onLeave.remove(_leave);
    online.removeListener(_heard);
    super.dispose();
  }
}
