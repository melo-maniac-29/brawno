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

const hostEnded = 'The host ended the workout together. Yours goes on.';
const youEnded = 'You ended the workout together. Yours goes on.';
const youLeft = 'You left the workout together. Yours goes on.';
const removed = 'The host removed you from the workout together. Yours goes on.';
const timeUp = 'Time is up for the workout together. Yours goes on.';
const over = 'The workout together is over. Yours goes on.';

/// Said while something could not be told yet.
const othersLater = 'The others see this as soon as you are online.';

/// Said on signing out here before the leave could be told.
const leftAtSignOut = 'The others see that you left when you sign in here again, or when the workout together ends.';

/// A leave the service has not heard of yet: of whom, from what, and until when it matters.
typedef _Owed = ({String team, String account, int endsAt, String writeId});

/// What one is asked into.
typedef Preview = ({SignIn by, String host, TeamRoutine routine});

/// Phones sleep between sets, so nobody is away for a while without contact, and never while they
/// rest or just after.
const _awayAfter = 5 * 60 * 1000, _afterRest = 60 * 1000;

/// How long an answer that lets one into a session is still listened for, after it was given up on.
const _lateFor = Duration(minutes: 2);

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
    this.giveUp = const Duration(seconds: 15),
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

  /// How long starting or joining is waited for.
  final Duration giveUp;

  /// How many are being got into.
  var _entering = 0;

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

  /// Leaves still to be told. They are tried again until each session's end.
  var _owed = <_Owed>[];
  Future<void>? _paying;
  Timer? _payRetry;
  var _payTries = 0;

  /// Set from finishing until the service has the last word: the state then, or empty when this
  /// phone did not know it.
  Map<String, dynamic>? _farewell;
  var _confirming = false;

  /// The newest state of the workout, told or not.
  Map<String, dynamic>? _latest;

  /// Weights were hidden while the others could not be told.
  var _hideUnsent = false;

  /// The routine of a team workout joined without it being one's own: it can be kept afterwards.
  ({int workout, String plan})? keepOffer;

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

  Line? _line;
  StreamSubscription<String>? _listening;
  Timer? _retry, _ping, _settling, _ends, _cheered, _told;
  var _welcomed = false, _heardSince = true, _dialing = false, _inView = true, _seen = false, _disposed = false;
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

  /// The place in the routine of the exercise this phone is at, as the others are told it.
  int? get myPlace => _latest?['exercise'] as int?;

  bool get hideWeights => _hideWeights;
  set hideWeights(bool hide) {
    _hideWeights = hide;
    _hideUnsent = hide && attached && !_welcomed;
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

  /// Whether a leave of this account is still to be told.
  bool owes(String account) => _owed.any((o) => o.account == account);

  /// The line to show while the others could not be told something, else null.
  String? get unsent {
    final waiting = !_welcomed && (_farewell != null || (attached && _hideUnsent));
    return waiting || owes(online.accountId ?? '') ? othersLater : null;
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
        _places = [...(json['places'] as List? ?? const []).cast<String>()];
        _farewell = json['farewell'] as Map<String, dynamic>?;
        _owed = [
          for (final o in json['owed'] as List? ?? const [])
            (
              team: (o as Map)['team'] as String,
              account: o['account'] as String,
              endsAt: o['ends_at'] as int,
              writeId: o['write_id'] as String,
            ),
        ];
        final offer = json['offer'] as Map<String, dynamic>?;
        if (offer != null) keepOffer = (workout: offer['workout'] as int, plan: offer['plan'] as String);
      }
    } on Object {
      // Unreadable: as if there were nothing to remember.
      _team = null;
    }
    // The page that would ask about it is gone.
    if (keepOffer?.workout != _live.workout?.id) keepOffer = null;
    // Finished while the app was away, or its data is gone.
    if (_workout != null && _live.workout?.id != _workout) _workout = null;
    _by = online.current;
    online.beforeSignOut = _signingOut;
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
          'places': _places,
          'farewell': _farewell,
          'owed': [
            for (final o in _owed) {'team': o.team, 'account': o.account, 'ends_at': o.endsAt, 'write_id': o.writeId},
          ],
          if (keepOffer case final offer?) 'offer': {'workout': offer.workout, 'plan': offer.plan},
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
      _tries = _payTries = 0;
      _retry?.cancel();
      _payRetry?.cancel();
    }
    _check();
  }

  /// Brings the socket and what was last said in line with how things are now.
  void _check() {
    if (_disposed) return;
    if (_inView &&
        _paying == null &&
        !(_payRetry?.isActive ?? false) &&
        _owed.any((o) => o.account == online.accountId)) {
      unawaited(_pay());
    }
    if (!identical(_by, online.current)) {
      final other = _by != null;
      _by = online.current;
      if (other) {
        notice = null;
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
    if (_workout == null) {
      // Finished: only the last word is still to be said.
      if (_farewell != null && _endsAt != 0 && _live.now() >= _endsAt - _offset) _farewell = null;
      if (_farewell == null || !_inView || elsewhere) return _drop();
      return _reach();
    }
    if (_live.workout?.id != _workout) {
      if (_seen) _ended(discarded: _live.discarding);
      return;
    }
    _seen = true;
    if (_endsAt != 0 && _live.now() >= _endsAt - _offset) return _overWith(timeUp);
    if (!_inView || elsewhere) {
      _drop();
    } else {
      _reach();
    }
    _publish();
  }

  /// Opens a socket, unless there is one, one is on its way, or it is not time yet.
  void _reach() {
    if (_line == null && !_dialing && !(_retry?.isActive ?? false)) unawaited(_connect());
  }

  /// Lets go of the socket.
  void _drop() {
    _round++;
    _retry?.cancel();
    _ping?.cancel();
    _settling?.cancel();
    final line = _line;
    _line = null;
    // An attempt still under way stays one: the next waits for it to settle.
    _welcomed = _confirming = false;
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
    _farewell = null;
    _latest = null;
    _hideUnsent = false;
    routine = null;
    info = null;
    _places = const [];
    _files = const {};
    _shipped.clear();
    heard = null;
    elsewhere = false;
    _sent = null;
    _n = _tries = _offset = 0;
    _seen = false;
  }

  void _overWith(String sentence) {
    // Nothing is said of the end of one whose workout is finished already.
    if (_workout != null) notice = sentence;
    _team = _workout = null;
    _clear();
    unawaited(_keep());
    notifyListeners();
  }

  /// Drops those of a plan's exercises that were only noted while reading it.
  Future<void> _forget(List<String> ids) async {
    try {
      await store.forgetUnseen(ids: ids);
    } on Object {
      // They stay, unseen.
    }
  }

  /// The workout that was in the session is over.
  void _ended({required bool discarded}) {
    if (discarded) {
      keepOffer = null;
      unawaited(_forget(_places));
      _owe();
      unawaited(_keep().then((_) => _pay()));
      return notifyListeners();
    }
    _workout = null;
    _settling?.cancel();
    // The last word: that this one is finished. It is kept until the service has it.
    if (!elsewhere) {
      _farewell = _latest ?? (_sent == null ? {} : jsonDecode(_sent!) as Map<String, dynamic>);
    }
    if (_welcomed) _sayFarewell();
    unawaited(_keep());
    _check();
    notifyListeners();
  }

  void _sayFarewell() {
    final kept = _farewell!;
    var state = kept.isEmpty ? (_members[_you]?.state ?? const TeamState()) : TeamState.fromJson(kept);
    state = state.done(hideWeights: _hideWeights);
    _line!.send(jsonEncode({'type': 'update', 'n': ++_n, 'state': state.toJson()}));
    // The answer to this comes after the service has the words before it.
    _confirming = true;
    _line!.send('ping');
  }

  /// Moves the session at hand to the leaves still to be told, and lets go of it here.
  void _owe() {
    final team = _team!, account = _account!;
    final endsAt = _endsAt;
    _owed = [
      ..._owed.where((o) => o.team != team || o.account != account),
      (team: team, account: account, endsAt: endsAt - _offset, writeId: _writeId()),
    ];
    _team = _workout = null;
    _clear();
  }

  /// Tells the leaves that are owed, those of whoever is signed in.
  Future<void> _pay() => _paying ??= _payAll().whenComplete(() => _paying = null);

  Future<void> _payAll() async {
    _payRetry?.cancel();
    final by = online.current;
    var told = false, failed = false;
    for (final owed in [..._owed]) {
      // Past the session's end there is nothing to leave.
      var done = owed.endsAt > 0 && _live.now() >= owed.endsAt;
      if (!done) {
        if (by == null || owed.account != by.accountId) continue;
        try {
          await online.act(by, 'DELETE', '/v1/teams/${owed.team}/members/${owed.account}', writeId: owed.writeId);
          done = true;
        } on Problem catch (p) {
          done = !p.waits && p.code != 'signed_out';
        } on Object {
          // An answer nobody expected: tried again.
        }
      }
      if (_disposed) return;
      if (done) {
        _owed.remove(owed);
        told = true;
      } else {
        failed = true;
      }
    }
    if (failed && _inView) _payRetry = Timer(_wait(_payTries++), _check);
    if (!failed) _payTries = 0;
    if (told) {
      if (unsent == null && notice == '$youLeft $othersLater') notice = youLeft;
      await _keep();
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> _signingOut(SignIn by) async {
    // Open on another phone, it stays that one's.
    if (_team == null || elsewhere || _account != by.accountId) return;
    _owe();
    await _keep();
    await _pay();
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
      _dialing = false;
      if (_stale(round)) {
        line.close();
        return _check();
      }
      _line = line;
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
      // The socket does not say why it was refused; this does.
      TeamInfo? current;
      var answered = false;
      if (!_stale(round)) {
        try {
          current = await _current(by);
          answered = true;
        } on Object {
          // Not reachable, an answer nobody expected, or signed out, which [_check] hears of.
        }
      }
      _dialing = false;
      if (_stale(round)) return _check();
      if (answered && current?.id != id) return _overWith(_live.now() >= _endsAt - _offset ? timeUp : over);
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
    if (text == 'pong') {
      if (_confirming && round == _round) _farewelled();
      return;
    }
    // One after another: the first takes a moment to read.
    _last = _last.then((_) async {
      if (_stale(round)) return;
      try {
        await _take(round, jsonDecode(text) as Map<String, dynamic>);
      } on Object catch (e) {
        debugPrint('team: a message was not understood: $e');
        // Without the welcome nothing works: asked for again.
        if (!_welcomed && !_stale(round)) {
          _drop();
          _again();
        }
      }
    });
  }

  void _farewelled() {
    _drop();
    _clear();
    unawaited(_keep());
    notifyListeners();
  }

  Future<void> _take(int round, Map<String, dynamic> m) async {
    switch (m['type']) {
      case 'welcome':
        final read = TeamRoutine(m['plan'] as Map<String, dynamic>);
        final plan = (await store.readPlan(json: jsonEncode(read.file))).routines.single;
        await _lookUp(read.ids.where((id) => !read.own.containsKey(id)));
        final places = [for (final e in plan.exercises) e.exerciseId];
        // Of the exercises the host made, only those the workout has stay on this phone.
        await _forget(places);
        if (_stale(round)) return;
        routine = read;
        _places = places;
        unawaited(_keep());
        _files = {for (var i = 0; i < _places.length; i++) _places[i]: read.ids[i]};
        _you = m['you'] as String;
        _offset = (m['now'] as int) - _live.now();
        final now = m['now'] as int;
        _endsAt = m['ends_at'] as int;
        _ends?.cancel();
        _ends = Timer(Duration(milliseconds: max(0, _endsAt - _offset - _live.now())), _check);
        news = null;
        final members = _each(m['members'], TeamMember.fromJson);
        // Whoever went while this phone was not listening is seen leaving only now.
        for (final member in members) {
          if (member.here) {
            _gone.remove(member.id);
          } else if (_members[member.id]?.here ?? false) {
            _gone[member.id] = now;
          }
        }
        _members.clear();
        for (final member in members) {
          _members[member.id] = member;
          await _learn(member.state);
        }
        if (_stale(round)) return;
        final mine = _members[_you];
        _n = max(_n, mine?.n ?? 0);
        _sent = mine == null || mine.n == 0 ? null : jsonEncode(mine.state.toJson());
        _welcomed = true;
        _hideUnsent = false;
        _tries = 0;
        if (_farewell != null) {
          _sayFarewell();
        } else {
          _publish();
        }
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

  /// What of [items] can be read, so that one that cannot does not hide the others.
  static List<T> _each<T>(Object? items, T Function(Map<String, dynamic>) read) {
    T? one(Object? item) {
      try {
        return read(item as Map<String, dynamic>);
      } on Object {
        return null;
      }
    }

    return [
      if (items is List)
        for (final item in items) ?one(item),
    ];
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
    // Also noted while cut off, for a finish that happens then.
    if (routine == null || !attached) return;
    _settling?.cancel();
    _settling = Timer(settle, () {
      final round = _round;
      _last = _last.then((_) => _say(round)).catchError((Object e) => debugPrint('team: not sent: $e'));
    });
  }

  Future<void> _say(int round) async {
    final rows = await _rows();
    final workout = _live.workout;
    if (_stale(round) || workout == null || workout.id != _workout) return;
    final state = stateOf(
      workout,
      rows,
      _places,
      (e) => _files[e.id] ?? (e.custom ? otherExercise : e.id),
      hideWeights: _hideWeights,
      nowMs: _live.now(),
      offsetMs: _offset,
    );
    _latest = state.toJson();
    final said = jsonEncode(_latest);
    if (!_welcomed || said == _sent) return;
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

  /// Leaves a session this phone finished a workout in. One that still runs elsewhere is not touched.
  /// Waits for any leave under way, so that it cannot arrive after what comes next.
  Future<void> _leaveFinished() async {
    final by = online.current;
    if (_team != null && !attached && by != null && _account == by.accountId) {
      _owe();
      await _keep();
    }
    await _pay();
  }

  void _attach(SignIn by, TeamInfo joined) {
    _still(by);
    _clear();
    notice = null;
    info = joined;
    _team = joined.id;
    _account = by.accountId;
    _workout = _live.workout!.id;
    _host = joined.host;
    _endsAt = joined.endsAt;
    _seen = true;
    _owed.removeWhere((o) => o.team == joined.id && o.account == by.accountId);
    unawaited(_keep());
    _check();
    notifyListeners();
  }

  /// Leaves a session that was got into for a workout which is over by now.
  Future<void> _letGo(SignIn by, TeamInfo joined) async {
    _still(by);
    _clear();
    _team = joined.id;
    _account = by.accountId;
    _endsAt = joined.endsAt;
    _owe();
    await _keep();
    await _pay();
  }

  /// A request that makes this account a member. Given up on after [giveUp], but still listened for: an
  /// answer that comes late is answered by leaving, or the others would see somebody who trains alone.
  Future<TeamInfo> _enterBy(SignIn by, String path, Object? body) {
    final answer = online
        .act(by, 'POST', path, body: body, writeId: _writeId(), timeout: _lateFor)
        .then(TeamInfo.fromJson);
    return answer.timeout(
      giveUp,
      onTimeout: () {
        unawaited(answer.then((joined) => _leaveLate(by, joined), onError: (Object _) {}));
        throw Problem('timeout');
      },
    );
  }

  /// Owes a leave of [joined], unless it is the session at hand or one is being got into again.
  Future<void> _leaveLate(SignIn by, TeamInfo joined) async {
    if (_disposed || _entering > 0 || joined.id == _team) return;
    _owed = [..._owed, (team: joined.id, account: by.accountId, endsAt: joined.endsAt, writeId: _writeId())];
    await _keep();
    await _pay();
  }

  /// Starts a team workout from the running workout.
  Future<void> start() async {
    final by = _me;
    _entering++;
    try {
      await _leaveFinished();
      final workout = _live.workout!;
      final plan = await teamPlan(workout, await _rows());
      final joined = await _enterBy(by, '/v1/teams', plan);
      _still(by);
      if (_live.workout?.id != workout.id) return await _letGo(by, joined);
      _attach(by, joined);
    } finally {
      _entering--;
    }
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

  /// Joins. A workout already running comes along as it is. Without one, the routine is started, and
  /// only kept among the person's own if they say so afterwards.
  Future<void> join(Preview preview, {String? code, String? invited}) =>
      _enter(preview.by, preview.routine.file, '/v1/teams/join', {'code': ?code, 'team': ?invited});

  /// Starts the team workout of the planned one [meet] at [start], or gets into it: whoever is first
  /// starts it. [plan] is its plan file.
  Future<void> startPlanned(String meet, int start, Map<String, dynamic> plan) =>
      _enter(_me, plan, '/v1/meets/$meet/start', {'start': start});

  /// The workout of the plan [file] on one's own, when the others' one is over or full.
  Future<void> startAlone(Map<String, dynamic> file) async {
    if (_live.workout != null) return;
    final routine = (await store.readPlan(json: jsonEncode(file))).routines.single;
    try {
      final mine = await store.savedRoutine(routine: routine);
      if (mine != null) {
        await _live.start(mine);
      } else if (await _live.startUnsaved(routine)) {
        keepOffer = (workout: _live.workout!.id, plan: jsonEncode(file));
      }
    } finally {
      await _forget([for (final e in routine.exercises) e.exerciseId]);
    }
  }

  Future<void> _enter(SignIn by, Map<String, dynamic> file, String path, Map<String, Object?> body) async {
    final running = _live.workout?.id;
    // Read first: a plan this version cannot read must not leave the account in a session.
    final routine = running == null ? (await store.readPlan(json: jsonEncode(file))).routines.single : null;
    _entering++;
    try {
      await _leaveFinished();
      final joined = await _enterBy(by, path, body);
      if (routine != null && _live.workout == null) {
        final mine = await store.savedRoutine(routine: routine);
        _still(by);
        if (mine != null) {
          await _live.start(mine);
        } else if (await _live.startUnsaved(routine)) {
          keepOffer = (workout: _live.workout!.id, plan: jsonEncode(file));
        }
      }
      _still(by);
      if (_live.workout == null || (running != null && _live.workout!.id != running)) {
        await _letGo(by, joined);
        if (running == null) throw Problem('bad_answer');
        return;
      }
      _attach(by, joined);
    } finally {
      _entering--;
      // Without a workout that has them, nothing of the host's stays.
      if (routine != null) await _forget([for (final e in routine.exercises) e.exerciseId]);
    }
  }

  /// Keeps the routine of [keepOffer] among one's own.
  Future<void> keepOffered() async {
    final offer = keepOffer;
    if (offer == null) return;
    await store.keepRoutine(routine: (await store.readPlan(json: offer.plan)).routines.single);
    keepOffer = null;
    dataChanged.value++;
    await _keep();
    notifyListeners();
  }

  /// The done page of [workout] is gone: what was not kept is not wanted.
  void dropOffer(int workout) {
    if (keepOffer?.workout != workout) return;
    keepOffer = null;
    unawaited(_keep());
  }

  /// Leaves whatever session the account is in, here or on another phone.
  Future<void> leaveCurrent() async {
    final by = _me;
    final current = await _current(by);
    if (current == null) return;
    await _ask(by, 'DELETE', '/v1/teams/${current.id}/members/${by.accountId}');
    if (_team == current.id) _overWith(youLeft);
  }

  /// Never fails: without the service the phone lets go, and tells it when it can.
  Future<void> leave() async {
    if (_team == null) return;
    notice = youLeft;
    _owe();
    notifyListeners();
    await _keep();
    await _pay();
    if (unsent != null && notice == youLeft) {
      notice = '$youLeft $othersLater';
      notifyListeners();
    }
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

  Future<List<Person>> friends() async => _each((await _ask(_me, 'GET', '/v1/me/friends'))['items'], Person.fromJson);

  Future<void> invite(String account) async => _ask(_me, 'PUT', '/v1/teams/$_team/invites/$account');

  Future<List<TeamInvite>> invites() async =>
      _each((await _ask(_me, 'GET', '/v1/me/invites'))['items'], TeamInvite.fromJson);

  Future<void> decline(String invited) async => _ask(_me, 'DELETE', '/v1/me/invites/$invited');

  void read() {
    notice = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _live.removeListener(_check);
    online.removeListener(_check);
    online.beforeSignOut = null;
    _payRetry?.cancel();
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
          section: group.first.section,
          notes: '',
          alternatives: const [],
          sets: [
            for (final row in group)
              for (final (i, set) in row.sets.indexed) _asPlanned(set, planned[row.id]!.sets.elementAtOrNull(i)),
          ],
        ),
  ];
  return _planFile(workout.name, exercises);
}

/// The file of [routine] alone, as the others get it: without notes, weights or other exercises it names.
Future<String> planFileOf(Routine routine) => _planFile(routine.name, [
  for (final e in routine.exercises)
    RoutineExercise(
      exerciseId: e.exerciseId,
      section: e.section,
      notes: '',
      alternatives: const [],
      sets: [
        for (final set in e.sets)
          PlannedSet(
            setType: set.setType,
            target: Values(reps: set.target.reps, durationS: set.target.durationS, distanceM: set.target.distanceM),
            repsMax: set.repsMax,
            restS: set.restS,
          ),
      ],
    ),
]);

Future<String> _planFile(String name, List<RoutineExercise> exercises) => store.writePlan(
  plan: Plan(
    title: name,
    about: '',
    author: '',
    place: Place.gym,
    days: 1,
    week: const [],
    routines: [Routine(id: 0, name: name, exercises: exercises)],
  ),
);

/// What was planned for [set], never what was done: one added on the way counts as planned until it is
/// done, and as nothing afterwards.
PlannedSet _asPlanned(WorkoutSet set, PlannedSet? planned) => PlannedSet(
  setType: set.setType,
  target: planned?.target ?? (set.doneAtMs == null ? set.values : const Values()),
  repsMax: planned?.repsMax,
  restS: set.restS.clamp(0, 3600),
);
