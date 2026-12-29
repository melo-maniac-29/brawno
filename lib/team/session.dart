/// The team workout the running workout is in. The workout itself never waits for this: it is only
/// listened to, and everything here may fail without touching it.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:fit_app/app.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/team/line.dart';
import 'package:fit_app/team/state.dart';
import 'package:fit_app/team/wire.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:flutter/foundation.dart';

/// Null when the app was built without the online part: then it shows nothing of this.
TeamSession? team;

const hostEnded = 'The host ended the team workout. Yours goes on.';
const youEnded = 'You ended the team workout. Yours goes on.';
const youLeft = 'You left the team workout. Yours goes on.';
const removed = 'The host removed you from the team workout. Yours goes on.';
const timeUp = 'The team workout reached its time limit. Yours goes on.';
const over = 'The team workout is over. Yours goes on.';

/// What one is asked into.
typedef Preview = ({SignIn by, String host, TeamRoutine routine});

/// Phones sleep between sets, so nobody is away for a while without contact, and never while they
/// rest or just after.
const _awayAfter = 5 * 60 * 1000, _afterRest = 60 * 1000;

/// 1, 2, 4 … seconds, then every minute.
Duration _backoff(int tries) => Duration(seconds: min(60, 1 << min(tries, 6)));

class TeamSession extends ChangeNotifier {
  TeamSession(
    this.online, {
    Memo? memo,
    Dial? dial,
    Duration Function(int tries)? wait,
    LiveModel? workout,
    Future<List<RunningRow>> Function()? rows,
    this.settle = const Duration(milliseconds: 400),
    this.pingEvery = const Duration(seconds: 30),
    this.newsFor = const Duration(seconds: 8),
  }) : _memo = memo ?? PhoneMemo(),
       _dial = dial ?? dialSocket,
       _wait = wait ?? _backoff,
       _given = workout,
       _rows = rows ?? store.runningRows;

  final Online online;

  /// The app's own running workout and its rows; the story test stands in more than one phone.
  final LiveModel? _given;
  final Future<List<RunningRow>> Function() _rows;
  LiveModel get _live => _given ?? live;
  final Memo _memo;
  final Dial _dial;
  final Duration Function(int tries) _wait;

  /// How long to wait before the try after [tries] failed ones.
  Duration backoff(int tries) => _wait(tries);

  /// Changes this close together are told as one.
  final Duration settle;
  final Duration pingEvery;

  /// How long whoever just finished a set says more.
  final Duration newsFor;

  /// The sign-in last seen. What was said to or about another is not shown to the next.
  SignIn? _by;

  // Remembered on the phone.
  String? _team, _account;

  /// The workout that is in [_team]. Null once it was finished: the session is then only left, at
  /// the next chance.
  int? _workout;
  var _host = false;
  var _endsAt = 0;
  var _hideWeights = false, _cheersOn = true;

  // Of the session at hand.
  String? _you;
  TeamRoutine? routine;

  /// The routine's exercise at each place, by its id on this phone, and what the others' are called.
  List<String> _places = const [];
  Map<String, String> _files = const {};
  final _shipped = <String, Exercise>{};
  final _members = <String, TeamMember>{};

  /// When each was seen to disconnect, by the service's clock.
  final _gone = <String, int>{};
  var _offset = 0;

  /// The code and the link, for the host.
  TeamInfo? info;

  /// Another phone of the same account took this one's place.
  var elsewhere = false;

  /// Why the last session ended, until it was read.
  String? notice;

  /// Who has just finished a set, for a short while.
  String? news;

  /// A cheer just received.
  ({String id, String from, Cheer cheer})? heard;

  /// Who the finished workout of this id was trained with. Only in memory.
  ({int workout, List<String> names})? company;

  Line? _line;
  StreamSubscription<String>? _listening;
  Timer? _retry, _ping, _settling, _ends, _cheered, _told;
  var _welcomed = false, _heardSince = true, _dialing = false, _inView = true, _seen = false;
  var _tries = 0;

  /// Goes up whenever the socket in use is given up, so that late answers of it are dropped.
  var _round = 0;
  var _n = 0;
  String? _sent;
  Future<void> _last = Future.value();

  /// Whether the running workout is in a team workout.
  bool get attached => _team != null && _workout != null && _live.workout?.id == _workout;

  /// Whether the others are being heard from.
  bool get connected => _welcomed;
  bool get hosting => _host;

  /// The others, in the order they came.
  List<TeamMember> get others => [
    for (final m in _members.values)
      if (m.id != _you) m,
  ];

  /// Whether it is time to say that [member] is not there. Until then their last state is shown as
  /// it is.
  bool away(TeamMember member) {
    final state = member.state;
    if (member.here || state.finished) return false;
    final now = _live.now() + _offset;
    final heard = max(member.at, _gone[member.id] ?? 0);
    return now >= heard + _awayAfter && now >= (state.restUntil ?? 0) + _afterRest;
  }

  bool get hideWeights => _hideWeights;
  set hideWeights(bool hide) {
    _hideWeights = hide;
    unawaited(_keep());
    _publish();
    notifyListeners();
  }

  /// Whether cheers are shown.
  bool get cheersOn => _cheersOn;
  set cheersOn(bool on) {
    _cheersOn = on;
    if (!on) heard = null;
    unawaited(_keep());
    notifyListeners();
  }

  Future<void> load() async {
    try {
      final text = await _memo.read();
      if (text != null) {
        final json = jsonDecode(text) as Map<String, dynamic>;
        _team = json['team'] as String?;
        _account = json['account'] as String?;
        _workout = json['workout'] as int?;
        _host = json['host'] as bool? ?? false;
        _endsAt = json['ends_at'] as int? ?? 0;
        _hideWeights = json['hide_weights'] as bool? ?? false;
        _cheersOn = json['cheers'] as bool? ?? true;
      }
    } on Object {
      // Unreadable: as if there were nothing to remember.
      _team = null;
    }
    // Finished while the app was away, or its data is gone.
    if (_workout != null && _live.workout?.id != _workout) _workout = null;
    _by = online.current;
    _live.addListener(_check);
    online.addListener(_check);
    _check();
  }

  Future<void> _keep() async {
    try {
      await _memo.write(
        jsonEncode({
          'team': _team,
          'account': _account,
          'workout': _workout,
          'host': _host,
          'ends_at': _endsAt,
          'hide_weights': _hideWeights,
          'cheers': _cheersOn,
        }),
      );
    } on Object {
      // Then a restart forgets it, and the session runs out by itself.
    }
  }

  /// Whether the app is in view. Out of view there is no socket.
  set inView(bool yes) {
    _inView = yes;
    if (yes) {
      _tries = 0;
      _retry?.cancel();
    }
    _check();
  }

  /// Brings the socket and what was last said in line with how things are now.
  void _check() {
    if (!identical(_by, online.current)) {
      final other = _by != null;
      _by = online.current;
      if (other) {
        notice = null;
        company = null;
        heard = null;
        notifyListeners();
      }
    }
    if (_team == null) return _drop();
    if (online.accountId != _account) {
      // Signed out, or someone else: nothing of theirs is kept.
      _team = _workout = null;
      _clear();
      unawaited(_keep());
      return notifyListeners();
    }
    if (_workout == null) return _drop();
    if (_live.workout?.id != _workout) {
      if (_seen) _ended(discarded: _live.discarding);
      return;
    }
    _seen = true;
    if (_endsAt != 0 && _live.now() >= _endsAt - _offset) return _overWith(timeUp);
    if (!_inView || elsewhere) return _drop();
    if (_line == null && !_dialing && !(_retry?.isActive ?? false)) {
      unawaited(_connect());
    } else {
      _publish();
    }
  }

  /// Lets go of the socket.
  void _drop() {
    _round++;
    _retry?.cancel();
    _ping?.cancel();
    _settling?.cancel();
    final line = _line;
    _line = null;
    _welcomed = _dialing = false;
    unawaited(_listening?.cancel());
    _listening = null;
    line?.close();
  }

  void _clear() {
    _drop();
    _ends?.cancel();
    _cheered?.cancel();
    _told?.cancel();
    news = null;
    _members.clear();
    _gone.clear();
    _you = null;
    routine = null;
    info = null;
    _places = const [];
    _files = const {};
    _shipped.clear();
    heard = null;
    elsewhere = false;
    _sent = null;
    _n = _tries = _offset = _endsAt = 0;
    _seen = false;
  }

  void _overWith(String sentence) {
    notice = sentence;
    _team = _workout = null;
    _clear();
    unawaited(_keep());
    notifyListeners();
  }

  /// The workout that was in the session is over.
  void _ended({required bool discarded}) {
    final workout = _workout!, id = _team!;
    if (discarded) {
      _team = _workout = null;
      _clear();
      unawaited(_keep());
      notifyListeners();
      if (online.current case final by?) unawaited(_quietlyLeave(by, id));
      return;
    }
    final names = [for (final m in others) m.name];
    if (names.isNotEmpty) company = (workout: workout, names: names);
    // The last word: that this one is finished.
    final said = _sent;
    if (_welcomed && said != null) {
      final state = TeamState.fromJson(jsonDecode(said) as Map<String, dynamic>).done();
      _line?.send(jsonEncode({'type': 'update', 'n': ++_n, 'state': state.toJson()}));
    }
    _workout = null;
    _clear();
    unawaited(_keep());
    notifyListeners();
  }

  /// Whether what was begun in [round] is to be dropped: the socket was given up, or its account is
  /// no longer the one signed in.
  bool _stale(int round) => round != _round || online.accountId != _account;

  Future<void> _connect() async {
    final round = _round, id = _team!;
    final by = online.current;
    if (by == null) return;
    _dialing = true;
    final base = online.api.base;
    final url = base.replace(scheme: base.scheme == 'http' ? 'ws' : 'wss', path: '/v1/teams/$id/socket');
    try {
      final line = await _dial(url, {'Authorization': 'Bearer ${by.token}'});
      if (_stale(round)) return line.close();
      _line = line;
      _dialing = false;
      _listening = line.messages.listen(
        (text) => _hear(round, text),
        onError: (Object _) {},
        onDone: () => _last = _last.then((_) => _closed(round, line.closeCode)),
      );
      line.send(jsonEncode({'type': 'hello', 'v': 1}));
      _heardSince = true;
      _ping = Timer.periodic(pingEvery, (_) {
        // Nothing since the last ping: the connection is dead without saying so.
        if (!_heardSince) return _closed(round, null);
        _heardSince = false;
        line.send('ping');
      });
    } on Object {
      if (_stale(round)) return;
      _dialing = false;
      // The socket does not say why it was refused; this does.
      try {
        final current = await _current(by);
        if (_stale(round)) return;
        if (current?.id != id) return _overWith(_live.now() >= _endsAt - _offset ? timeUp : over);
      } on Problem {
        // Not reachable, or signed out, which [_check] hears of.
        if (_stale(round)) return;
      }
      _again();
    }
  }

  void _again() {
    _retry?.cancel();
    _retry = Timer(_wait(_tries++), _check);
  }

  void _closed(int round, int? code) {
    if (round != _round) return;
    _drop();
    switch (code) {
      case 4000:
        elsewhere = true;
      case 4001:
        return _overWith(over);
      case 1003 || 1008 || 1009:
        // Sent what was not wanted: not to be tried again at once.
        _tries = max(_tries, 6);
        _again();
      default:
        _again();
    }
    notifyListeners();
  }

  /// Takes this phone back from the other one.
  void comeBack() {
    elsewhere = false;
    _check();
    notifyListeners();
  }

  void _hear(int round, String text) {
    _heardSince = true;
    if (text == 'pong') return;
    // One after another: the first takes a moment to read.
    _last = _last.then((_) async {
      if (_stale(round)) return;
      try {
        await _take(round, jsonDecode(text) as Map<String, dynamic>);
      } on Object catch (e) {
        debugPrint('team: a message was not understood: $e');
      }
    });
  }

  Future<void> _take(int round, Map<String, dynamic> m) async {
    switch (m['type']) {
      case 'welcome':
        final read = TeamRoutine(m['plan'] as Map<String, dynamic>);
        final plan = (await store.readPlan(json: jsonEncode(read.file))).routines.single;
        await _lookUp(read.ids.where((id) => !read.own.containsKey(id)));
        if (_stale(round)) return;
        routine = read;
        _places = [for (final e in plan.exercises) e.exerciseId];
        _files = {for (var i = 0; i < _places.length; i++) _places[i]: read.ids[i]};
        _you = m['you'] as String;
        _offset = (m['now'] as int) - _live.now();
        _endsAt = m['ends_at'] as int;
        _ends?.cancel();
        _ends = Timer(Duration(milliseconds: max(0, _endsAt - _offset - _live.now())), _check);
        news = null;
        _members.clear();
        for (final each in m['members'] as List) {
          final member = TeamMember.fromJson(each as Map<String, dynamic>);
          _members[member.id] = member;
          await _learn(member.state);
        }
        if (_stale(round)) return;
        final mine = _members[_you];
        _n = max(_n, mine?.n ?? 0);
        _sent = mine == null || mine.n == 0 ? null : jsonEncode(mine.state.toJson());
        _welcomed = true;
        _tries = 0;
        _publish();
      case 'member':
        final member = TeamMember.fromJson(m['member'] as Map<String, dynamic>);
        await _learn(member.state);
        if (_stale(round)) return;
        final before = _members[member.id];
        if (before != null && _done(member.state) > _done(before.state)) _tell(member.id);
        if (member.here) {
          _gone.remove(member.id);
        } else if (_members[member.id]?.here ?? false) {
          _gone[member.id] = _live.now() + _offset;
        }
        _members[member.id] = member;
      case 'gone':
        final id = m['id'] as String;
        if (id == _you) {
          return _overWith(switch (m['why']) {
            'removed' => removed,
            'left' => youLeft,
            _ => over,
          });
        }
        _members.remove(id);
      case 'cheer':
        final from = _members[m['from']]?.name;
        final cheer = Cheer.values.asNameMap()[m['cheer']];
        if (!_cheersOn || from == null || cheer == null) return;
        heard = (id: m['from'] as String, from: from, cheer: cheer);
        _cheered?.cancel();
        _cheered = Timer(const Duration(seconds: 5), () {
          heard = null;
          notifyListeners();
        });
      case 'ended':
        return _overWith(_live.now() >= _endsAt - _offset ? timeUp : (_host ? youEnded : hostEnded));
      default:
        return;
    }
    notifyListeners();
  }

  static int _done(TeamState state) => state.exercises.fold(0, (n, e) => n + e.sets.length);

  void _tell(String id) {
    news = id;
    _told?.cancel();
    _told = Timer(newsFor, () {
      news = null;
      notifyListeners();
    });
  }

  /// Looks up the shipped exercises someone else does.
  Future<void> _learn(TeamState state) async {
    await _lookUp(
      [
        ?state.doing,
        for (final e in state.exercises) ?e.swapped,
      ].where((id) => !(routine?.own.containsKey(id) ?? false) && id != otherExercise),
    );
  }

  Future<void> _lookUp(Iterable<String> ids) async {
    for (final id in ids.toSet()) {
      if (_shipped.containsKey(id)) continue;
      try {
        _shipped[id] = await store.exercise(id: id);
      } on Object {
        // One this version does not know.
      }
    }
  }

  /// What [member] does at [place], as they swapped it or as the routine says.
  String exerciseName(int place, String? swapped) {
    final id = swapped ?? (place < (routine?.ids.length ?? 0) ? routine!.ids[place] : null);
    return routine?.own[id]?.name ?? _shipped[id]?.name ?? 'Another exercise';
  }

  /// Every exercise of the routine, by name.
  List<String> get exerciseNames => [for (var i = 0; i < (routine?.ids.length ?? 0); i++) exerciseName(i, null)];

  /// How sets of it are written.
  Kind kindOf(int place, String? swapped, TeamSet set) {
    final id = swapped ?? (place < (routine?.ids.length ?? 0) ? routine!.ids[place] : null);
    final known = _shipped[id]?.kind;
    if (known != null) return known;
    return set.seconds != null || set.metres != null ? Kind.distanceDuration : Kind.weightReps;
  }

  /// Seconds left of their rest, or 0.
  int restLeft(TeamState state) {
    final until = state.restUntil;
    return until == null ? 0 : max(0, (until - _offset - _live.now() + 999) ~/ 1000);
  }

  void _publish() {
    if (!_welcomed || !attached) return;
    _settling?.cancel();
    _settling = Timer(settle, () {
      final round = _round;
      _last = _last.then((_) => _say(round)).catchError((Object e) => debugPrint('team: not sent: $e'));
    });
  }

  Future<void> _say(int round) async {
    final rows = await _rows();
    final workout = _live.workout;
    if (_stale(round) || !_welcomed || workout == null || workout.id != _workout) return;
    final state = stateOf(
      workout,
      rows,
      _places,
      (e) => _files[e.id] ?? (e.custom ? otherExercise : e.id),
      hideWeights: _hideWeights,
      nowMs: _live.now(),
      offsetMs: _offset,
    );
    final said = jsonEncode(state.toJson());
    if (said == _sent) return;
    _sent = said;
    _line!.send(jsonEncode({'type': 'update', 'n': ++_n, 'state': state.toJson()}));
  }

  void cheer(Cheer cheer, {String? to}) {
    if (!_welcomed) return;
    _line!.send(jsonEncode({'type': 'cheer', 'n': _live.now(), 'to': ?to, 'cheer': cheer.name}));
  }

  // What follows asks the service, and throws a Problem when it cannot. Each piece of work is for the
  // sign-in it began under, and ends with it.

  SignIn get _me => online.current ?? (throw Problem('signed_out'));

  /// Throws when [by] is no longer signed in.
  void _still(SignIn by) {
    if (!identical(by, online.current)) throw Problem('signed_out');
  }

  static String _writeId() {
    final random = Random.secure();
    return [for (var i = 0; i < 16; i++) random.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
  }

  Future<Map<String, dynamic>> _ask(SignIn by, String method, String path, {Object? body}) {
    final writeId = method == 'GET' || path == '/v1/teams/look' ? null : _writeId();
    return online.act(by, method, path, body: body, writeId: writeId);
  }

  Future<TeamInfo?> _current(SignIn by) async {
    final json = (await _ask(by, 'GET', '/v1/me/team'))['team'];
    return json == null ? null : TeamInfo.fromJson(json as Map<String, dynamic>);
  }

  /// Asks again for the code and the link, which are not kept.
  Future<void> refresh() async {
    final current = await _current(_me);
    if (current != null && current.id == _team) {
      info = current;
      notifyListeners();
    }
  }

  Future<void> _quietlyLeave(SignIn by, String id) async {
    try {
      await _ask(by, 'DELETE', '/v1/teams/$id/members/${by.accountId}');
    } on Problem {
      // It runs out by itself.
    }
  }

  /// Leaves a session this phone finished a workout in. One that still runs elsewhere is not touched.
  Future<void> _leaveFinished() async {
    final id = _team, by = online.current;
    if (id == null || attached || by == null || _account != by.accountId) return;
    await _quietlyLeave(by, id);
    if (_team == id && identical(by, online.current)) {
      _team = null;
      await _keep();
    }
  }

  void _attach(SignIn by, TeamInfo joined) {
    _still(by);
    _clear();
    notice = null;
    company = null;
    info = joined;
    _team = joined.id;
    _account = by.accountId;
    _workout = _live.workout!.id;
    _host = joined.host;
    _endsAt = joined.endsAt;
    _seen = true;
    unawaited(_keep());
    _check();
    notifyListeners();
  }

  /// Starts a team workout from the running workout.
  Future<void> start() async {
    final by = _me;
    await _leaveFinished();
    final plan = await teamPlan(_live.workout!, await _rows());
    final json = await _ask(by, 'POST', '/v1/teams', body: plan);
    _attach(by, TeamInfo.fromJson(json));
  }

  /// What one would join: by a [code], or by the [invited] session.
  Future<Preview> look({String? code, String? invited}) async {
    final by = _me;
    await _leaveFinished();
    final json = await _ask(by, 'POST', '/v1/teams/look', body: {'code': ?code, 'team': ?invited});
    try {
      return (by: by, host: json['host'] as String, routine: TeamRoutine(json['plan'] as Map<String, dynamic>));
    } on Object {
      throw Problem('bad_answer');
    }
  }

  /// Joins. A workout already running comes along as it is; without one, the routine is kept among
  /// the person's own and started.
  Future<void> join(Preview preview, {String? code, String? invited}) async {
    final by = preview.by;
    _still(by);
    // Read first: a plan this version cannot read must not leave the account in a session.
    final routine = _live.workout == null
        ? (await store.readPlan(json: jsonEncode(preview.routine.file))).routines.single
        : null;
    final joined = TeamInfo.fromJson(await _ask(by, 'POST', '/v1/teams/join', body: {'code': ?code, 'team': ?invited}));
    if (routine != null && _live.workout == null) {
      final id = await store.keepRoutine(routine: routine);
      dataChanged.value++;
      _still(by);
      await _live.start(id);
    }
    if (_live.workout == null) {
      await _quietlyLeave(by, joined.id);
      throw Problem('bad_answer');
    }
    _attach(by, joined);
  }

  /// Leaves whatever session the account is in, here or on another phone.
  Future<void> leaveCurrent() async {
    final by = _me;
    final current = await _current(by);
    if (current == null) return;
    await _ask(by, 'DELETE', '/v1/teams/${current.id}/members/${by.accountId}');
    if (_team == current.id) _overWith(youLeft);
  }

  /// Never fails: without the service the phone lets go, and leaves when it next can.
  Future<void> leave() async {
    final id = _team;
    if (id == null) return;
    notice = youLeft;
    _workout = null;
    _clear();
    notifyListeners();
    await _keep();
    await _leaveFinished();
  }

  Future<void> end() async {
    final id = _team;
    await _ask(_me, 'DELETE', '/v1/teams/$id');
    if (_team == id) _overWith(youEnded);
  }

  Future<void> remove(String member) async {
    final id = _team;
    await _ask(_me, 'DELETE', '/v1/teams/$id/members/$member');
    if (_team != id) return;
    _members.remove(member);
    notifyListeners();
  }

  Future<List<Person>> friends() async => [
    for (final p in (await _ask(_me, 'GET', '/v1/me/friends'))['items'] as List)
      Person.fromJson(p as Map<String, dynamic>),
  ];

  Future<void> invite(String account) async => _ask(_me, 'PUT', '/v1/teams/$_team/invites/$account');

  Future<List<TeamInvite>> invites() async => [
    for (final i in (await _ask(_me, 'GET', '/v1/me/invites'))['items'] as List)
      TeamInvite.fromJson(i as Map<String, dynamic>),
  ];

  Future<void> decline(String invited) async => _ask(_me, 'DELETE', '/v1/me/invites/$invited');

  void read() {
    notice = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _live.removeListener(_check);
    online.removeListener(_check);
    _clear();
    super.dispose();
  }
}

/// The running workout as the plan file of a team workout: its exercises and sets as they were
/// planned, with no weights and no notes.
Future<String> teamPlan(Workout workout, List<RunningRow> rows) async {
  final slots = <int, List<WorkoutExercise>>{};
  final planned = {for (final r in rows) r.id: r};
  for (final row in workout.exercises) {
    slots.putIfAbsent(planned[row.id]!.slot, () => []).add(row);
  }
  final exercises = <RoutineExercise>[
    for (final group in slots.values)
      if (group.any((row) => row.sets.isNotEmpty))
        RoutineExercise(
          exerciseId: planned[group.first.id]!.planned,
          notes: '',
          alternatives: const [],
          sets: [
            for (final row in group)
              for (final set in row.sets)
                PlannedSet(setType: set.setType, target: set.values, restS: set.restS.clamp(0, 3600)),
          ],
        ),
  ];
  return store.writePlan(
    plan: Plan(
      title: workout.name,
      about: '',
      author: '',
      place: Place.gym,
      days: 1,
      week: const [],
      routines: [Routine(id: 0, name: workout.name, exercises: exercises)],
    ),
  );
}
