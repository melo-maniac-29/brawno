/// The online part, when the app is built with one: who is signed in, and the changes on their way.
library;

import 'dart:async';
import 'dart:convert';

import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/platform.dart';
import 'package:fit_app/online/shown.dart' show sendShown, shownPath, takingAway;
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' show Outgoing;
import 'package:flutter/foundation.dart';

/// Given at build time with `--dart-define`. Without both, the app has no online part.
const _serviceUrl = String.fromEnvironment('BRAWNO_SERVICE');
const _googleClientId = String.fromEnvironment('BRAWNO_GOOGLE_CLIENT_ID');

/// Null when the app was built without the online part: then it shows nothing of it and asks nothing.
Online? online;

Online? configuredOnline({String url = _serviceUrl, String clientId = _googleClientId, bool debug = kDebugMode}) {
  final address = serviceAddress(url, debug: debug);
  if (address == null || clientId.isEmpty) return null;
  return Online(address, google: PhoneGoogle(clientId), vault: PhoneVault());
}

enum Sent { now, later }

/// The queued method of a plan the service has never had; it is sent as PUT. It tells that removing
/// it leaves nothing published, which the phone could not know otherwise.
const _first = 'NEW';

/// How often a change is tried while the service itself fails, before it is given up.
const _faultTries = 20;

const coachEnd = '/v1/coach/end';
const coachSharing = '/v1/coach/sharing';

/// The name of a queued change that only takes something from what a trainer sees.
const lessLabel = 'Sharing less with your trainer';

/// After this many faults in a row, a change that takes away no longer holds up the others.
const _faultsHeld = 5;

/// Ending coaching, sharing less, blocking, removing a follower and cancelling a planned workout go
/// before everything else that waits.
bool _takesAway(Outgoing change) =>
    change.path == coachEnd ||
    change.label == lessLabel ||
    (change.method == 'PUT' && change.path.startsWith('/v1/blocks/')) ||
    (change.method == 'DELETE' && change.path.startsWith('/v1/followers/')) ||
    // Cancelling a planned workout. One date of it waits its turn: the planning may still be before it.
    (change.method == 'DELETE' && change.path.startsWith('/v1/meets/') && !change.path.contains('?'));

/// One sign-in on this phone. Whatever is begun for it is finished for it or not at all: it can end,
/// and another begin, during any wait.
class SignIn {
  SignIn._(this.token, this.accountId, {required this.adult});
  final String token, accountId;

  /// Turns true on the day someone turns 18.
  bool adult;
}

/// Tells its listeners when someone signs in or out, and when waiting changes are sent or given up.
class Online extends ChangeNotifier {
  Online(
    Uri base, {
    required this.google,
    required this.vault,
    Send? send,
    this.retryAfter = const Duration(minutes: 1),
    this.now = DateTime.now,
  }) {
    api = Api(base, token: () => _session?.token, send: send, heardMe: _heardMe);
  }

  Future<void> _heardMe(String token, Map<String, dynamic> me) async {
    final by = _session;
    if (by == null || by.token != token || me['adult'] is! bool || me['adult'] == by.adult) return;
    by.adult = me['adult'] as bool;
    try {
      await vault.write(_record(by));
    } on Object {
      // Heard again another time.
    }
    notifyListeners();
  }

  /// The clock, by which what is sent of one's training is worked out.
  final DateTime Function() now;

  /// How soon what had to wait is tried again while the app is open.
  final Duration retryAfter;
  late final Api api;
  final Google google;
  final Vault vault;

  SignIn? _session;

  /// What is kept for the account signed in beside its session, on this phone alone: it goes where the
  /// session goes.
  final kept = <String, Object?>{};

  /// Keeps [value] under [key] for the sign-in [by], if that is still the one.
  Future<void> keep(SignIn by, String key, Object? value) async {
    if (!identical(by, _session)) return;
    kept[key] = value;
    try {
      await vault.write(_record(by));
    } on Object {
      // Asked for again another time.
    }
  }

  String _record(SignIn by) => jsonEncode({
    'token': by.token,
    'account': by.accountId,
    'adult': by.adult,
    if (kept.isNotEmpty) 'kept': kept,
    if (_left.isNotEmpty) 'left': _left,
  });

  /// By account: what still has to be taken from what is shown, where the service ended the sign-in
  /// before it was sent. Only the same account takes it up again.
  final _left = <String, Object?>{};

  /// Whether the last session ended because the person left, and not because the service ended it.
  var leaving = false;

  /// The sending of what is shown that is under way.
  Future<void>? showing;

  /// What the service last refused of what was chosen to be shown.
  Problem? shownRefused;

  /// Whether this phone has signed in once, and whether the person has left since.
  var _been = false, _out = false;

  /// True until the first sign-in on this phone, and again after signing out or deleting the account:
  /// the app then shows its sign-in page in place of the tabs. A session the service ends, a deleted
  /// account and a phone without internet never lock anyone out of their training.
  bool get locked => _session == null && !_been;

  /// Locked because the person signed out or deleted their account here.
  bool get signedOut => locked && _out;

  /// Signed in and known to have no profile: nobody can follow or ask them.
  bool get nameless => (kept['me'] as Map?)?['name'] == '';

  /// "I opened the app", once a week (the service's week: Monday, UTC). It is all that is counted of
  /// using Brawno.
  Future<void> countOpen() async {
    final by = _session;
    if (by == null) return;
    final day = now().millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
    // 1970 began on a Thursday.
    final week = day - (day + 3) % 7;
    if (kept['opened'] == week) return;
    try {
      final answer = await act(by, 'POST', '/v1/me/opened');
      await keep(by, 'opened', week);
      await _heardMe(by.token, answer);
    } on Problem {
      // Said another time.
    }
  }

  /// Says that what is shown of the account should be read again.
  void changed() => notifyListeners();

  /// Run before signing out here, while the sign-in still works. It must not fail.
  Future<void> Function(SignIn by)? beforeSignOut;

  /// Goes up when lists of plans should be asked for again: signing in or out, blocking, publishing.
  var lists = 0;

  String? get accountId => _session?.accountId;

  /// The sign-in there is now, to hold what is begun against; null when signed out.
  SignIn? get current => _session;
  bool get signedIn => _session != null;

  /// False for someone signed in and under 18.
  bool get adult => _session?.adult ?? true;

  /// The page behind a plan's shared link.
  String shareLink(String planId) => api.base.replace(path: '/p/$planId').toString();

  /// Reads the kept session.
  ///
  /// The vault never leaves the phone, the queue travels with the database. So a phone with nothing in
  /// its vault did not queue what it finds there: it is weeks old perhaps, and is dropped.
  Future<void> load() async {
    try {
      final stored = await vault.read();
      if (stored != null) {
        final json = jsonDecode(stored) as Map<String, dynamic>;
        _left.addAll((json['left'] as Map?)?.cast<String, Object?>() ?? const {});
        // No token after a session ended or the person left: what it left waits for signing in again.
        if (json['token'] == null) {
          _been = json['in'] == true;
          _out = json['out'] == true;
          return;
        }
        _been = true;
        _session = SignIn._(json['token'] as String, json['account'] as String, adult: json['adult'] as bool);
        kept.addAll((json['kept'] as Map?)?.cast<String, Object?>() ?? const {});
        return;
      }
    } on Object {
      // Unreadable: signing in again makes a new one. Something was kept, so this phone has signed in
      // before, and a broken key store must not lock anyone out of their training.
      _been = true;
      await vault.delete();
      try {
        await vault.write(jsonEncode({'in': true}));
      } on Object {
        // Found unreadable, or gone, at the next start.
      }
    }
    await store.outboxClear();
  }

  /// Forgets the session, which the service or the person has ended.
  Future<void> _end({bool keepQueue = true}) async {
    leaving = !keepQueue;
    final ended = _session;
    if (ended != null) {
      // Leaving by choice asked first, and drops it.
      final rest = keepQueue ? takingAway(kept['see']) : null;
      rest == null ? _left.remove(ended.accountId) : _left[ended.accountId] = rest;
    }
    _session = null;
    _held = null;
    kept.clear();
    _been = keepQueue;
    _out = !keepQueue;
    try {
      await vault.write(jsonEncode({keepQueue ? 'in' : 'out': true, if (_left.isNotEmpty) 'left': _left}));
    } on Object {
      // The phone cannot keep it just now. The token is dead, and is found to be at the next start.
    }
    lists++;
    notifyListeners();
  }

  /// Runs a read, again if someone else signed in or out before the answer. A session that has ended
  /// is forgotten, and the read is asked again without it.
  Future<T> ask<T>(Future<T> Function(Api api) read) async {
    while (true) {
      final asking = _session;
      try {
        final answer = await read(api.as(asking?.token));
        if (identical(asking, _session)) return answer;
      } on Problem catch (p) {
        if (identical(asking, _session)) {
          if (p.code != 'signed_out' || asking == null) rethrow;
          await _end();
        }
      }
    }
  }

  /// Who is signed in now, and whether they still are: for work of several steps, none of which may
  /// pass to someone else. Each request of it goes through [act]. Null when signed out.
  ({SignIn by, String account, bool Function() still})? hold() {
    final mine = _session;
    if (mine == null) return null;
    return (by: mine, account: mine.accountId, still: () => identical(mine, _session));
  }

  /// Told when someone signs out or deletes their account, to erase what was kept for them.
  final onLeave = <Future<void> Function()>[];

  /// One request for the sign-in [by] and no other: it is never sent again as someone else, and an
  /// answer that comes after [by] has ended is `signed_out`.
  Future<Map<String, dynamic>> act(
    SignIn by,
    String method,
    String path, {
    Object? body,
    String? writeId,
    Map<String, String?> query = const {},
    Duration? timeout,
  }) async {
    if (!identical(by, _session)) throw Problem('signed_out');
    try {
      final sender = timeout == null ? api : api.withTimeout(timeout);
      final answer = await sender.as(by.token).request(method, path, body: body, writeId: writeId, query: query);
      if (!identical(by, _session)) throw Problem('signed_out');
      return answer;
    } on Problem catch (p) {
      if (p.code == 'signed_out' && identical(by, _session)) await _end();
      rethrow;
    }
  }

  /// A Google token for signing in, or null if the person closed the picker.
  Future<String?> askGoogle() async => google.idToken(await api.nonce());

  /// [born] is needed for a new account: without it the answer is `birth_date_needed`, and the same
  /// token can be sent again with it.
  Future<void> signIn(String idToken, {({int year, int month})? born}) async {
    final given = await api.as(null).signIn(idToken, born: born);
    final adult = (await api.as(given.token).me()).adult;
    final by = SignIn._(given.token, given.accountId, adult: adult);
    kept.clear();
    final rest = _left.remove(by.accountId);
    if (rest != null) kept['see'] = rest;
    await vault.write(_record(by));
    _session = by;
    _been = true;
    _out = false;
    lists++;
    notifyListeners();
    // What an ended session left behind.
    if (rest != null || (await waiting()).isNotEmpty) unawaited(flush());
  }

  /// Forgets the session and whatever was still waiting. Works offline too.
  Future<void> signOut() async {
    final leaving = _session;
    if (leaving != null) await beforeSignOut?.call(leaving);
    try {
      await api.as(leaving?.token).write('DELETE', '/v1/sessions/current');
    } on Problem {
      // The token leaves this phone either way.
    }
    await _leave(leaving);
  }

  Future<void> signOutEverywhere() => _leaveWith('/v1/sessions');

  Future<void> deleteAccount() => _leaveWith('/v1/me');

  Future<void> _leaveWith(String path) async {
    final leaving = _session;
    try {
      await api.as(leaving?.token).write('DELETE', path);
    } on Problem catch (p) {
      if (p.code == 'signed_out' && identical(leaving, _session)) await _end();
      rethrow;
    }
    await _leave(leaving);
  }

  Future<void> _leave(SignIn? leaving) async {
    // Someone else has signed in meanwhile: theirs is not to be touched.
    if (_session != null && !identical(leaving, _session)) return;
    _retry?.cancel();
    if (leaving != null) {
      for (final change in await store.outbox(account: leaving.accountId)) {
        // Never sent, and about to be thrown away.
        if (change.method == _first) await store.unpublished(planId: _plan(change)!);
      }
    }
    await _end(keepQueue: false);
    await store.outboxClear();
    for (final leave in onLeave) {
      await leave();
    }
    try {
      await google.forget();
    } on Object {
      // Only which account was picked last.
    }
  }

  /// The id a routine or week is published under; null if it is not, or is about to be taken down.
  Future<String?> publishedAs({required String account, required bool week, required int localId}) async {
    final id = await store.published(account: account, week: week, id: localId);
    if (id == null) return null;
    final leaving = (await store.outbox(account: account))
        .any((c) => c.failed == null && c.method == 'DELETE' && c.path == '/v1/plans/$id');
    return leaving ? null : id;
  }

  /// The id to publish it under. That of a plan taken down can never be used again.
  Future<String> planId({required String account, required bool week, required int localId}) async {
    if (await publishedAs(account: account, week: week, localId: localId) == null) {
      final gone = await store.published(account: account, week: week, id: localId);
      if (gone != null) await store.unpublished(planId: gone);
    }
    return store.publishId(account: account, week: week, id: localId);
  }

  /// Queues the plan file [body] for a routine or week, and tries to send it.
  Future<Sent> publish(
    String label,
    String body, {
    required String account,
    required bool week,
    required int localId,
  }) async {
    final before = await publishedAs(account: account, week: week, localId: localId);
    final id = await planId(account: account, week: week, localId: localId);
    final path = '/v1/plans/$id';
    final first =
        before == null || (await store.outbox(account: account)).any((c) => c.method == _first && c.path == path);
    return change(label, first ? _first : 'PUT', path, body: body, account: account);
  }

  /// What last made a change wait.
  Problem? _held;

  /// Why what is queued has not been sent, and when it will be.
  String whyWaiting(DateTime now) => switch (_held?.code) {
    null || 'offline' => 'It will be sent when you are connected.',
    'daily_limit' => '${_held!.say(now)} It will be sent then.',
    'rate_limited' => 'Too many requests at once. It will be sent in a minute.',
    'timeout' => 'The service took too long to answer. It will be tried again.',
    _ => 'Something went wrong at our end. It will be tried again.',
  };

  /// How long to wait before asking again. Nothing is gained by asking before a used-up day is over.
  /// Never less than [retryAfter]: by a phone whose clock is ahead, that time has passed already.
  Duration waitFor(Problem? problem) {
    final left = problem?.retryAt?.difference(DateTime.now());
    // A timer drops what is less than a millisecond, so round up: just before the time, the service
    // would refuse again.
    final until = left == null ? null : Duration(milliseconds: left.inMilliseconds + 1);
    return until != null && until > retryAfter ? until : retryAfter;
  }

  /// What to say when an end of coaching cannot be sent.
  String whyNotEnded() {
    final held = _held;
    if (held == null || held.code == 'offline') return 'Connect to the internet first.';
    final at = held.retryAt?.toLocal();
    // The account's own limit never holds an end, so this is the service's.
    if (held.code != 'daily_limit' || at == null) return whyWaiting(DateTime.now());
    String two(int n) => '$n'.padLeft(2, '0');
    return 'The service is full for today. It will be sent after ${two(at.hour)}:${two(at.minute)}.';
  }

  /// The changes not yet sent, and those given up.
  Future<List<Outgoing>> waiting() async {
    final mine = _session;
    return mine == null ? const [] : store.outbox(account: mine.accountId);
  }

  /// Takes a change out of the queue, so that it is never sent.
  Future<void> dismiss(Outgoing change) async {
    await store.outboxRemove(id: change.id);
    final plan = _plan(change);
    // Without the only thing that would have published it, there is nothing under its id.
    if (change.method == _first &&
        !(await store.outbox(account: change.account)).any((c) => c.failed == null && c.path == change.path)) {
      await store.unpublished(planId: plan!);
    }
    // A refused one was undone when it was refused.
    if (change.failed == null && plan != null && change.path.endsWith('/use')) {
      final wanted = (jsonDecode(change.body) as Map)['consent'] as bool;
      await store.setCounted(account: change.account, planId: plan, counted: !wanted);
    }
    notifyListeners();
  }

  /// Makes a change: queues it, then tries to send everything. Throws the [Problem] if the service
  /// refuses this one at once. [account] is whom it was meant for, when that was settled earlier.
  Future<Sent> change(String label, String method, String path, {Object? body, String? account}) async {
    final mine = _session;
    if (mine == null || (account != null && account != mine.accountId)) throw Problem('signed_out');
    await _overtaken(mine.accountId, method, path, body);
    final added = await store.outboxAdd(
      change: Outgoing(
        id: 0,
        writeId: '',
        account: mine.accountId,
        method: method,
        path: path,
        body: body == null ? '' : (body is String ? body : jsonEncode(body)),
        label: label,
        attempts: 0,
      ),
    );
    await flush();
    final left = await store.outbox(account: mine.accountId);
    if (_refusals.remove(added.id) case final problem?) {
      await store.outboxRemove(id: added.id);
      notifyListeners();
      throw problem;
    }
    if (!identical(mine, _session)) throw Problem('signed_out');
    return left.any((c) => c.id == added.id) ? Sent.later : Sent.now;
  }

  /// Drops what a change about to go ahead of the queue would leave to be sent after it, and undo it
  /// or be refused.
  Future<void> _overtaken(String account, String method, String path, Object? body) async {
    if (path == coachEnd) await dropSharing(account);
    // What was still to be said about one that is cancelled would be refused, or make it anew.
    if (method == 'DELETE' && !path.contains('?') && path.startsWith('/v1/meets/')) {
      for (final change in await store.outbox(account: account)) {
        if (change.path == path || change.path.startsWith('$path/') || change.path.startsWith('$path?')) {
          await store.outboxRemove(id: change.id);
        }
      }
    }
    if (method != 'PUT' || !path.startsWith('/v1/blocks/')) return;
    final person = path.substring('/v1/blocks/'.length);
    for (final change in await store.outbox(account: account)) {
      if (change.path == path || change.path == '/v1/follows/$person') await store.outboxRemove(id: change.id);
    }
    // Blocking a trainer ends the coaching.
    if ((await store.coachMine(account: account))?.trainerId == person) await dropSharing(account);
  }

  /// Takes the changes of what a trainer sees out of the queue, but those for the coaching [keep].
  Future<void> dropSharing(String account, {String? keep}) async {
    for (final change in await store.outbox(account: account)) {
      if (change.path == coachSharing && (jsonDecode(change.body) as Map)['relation'] != keep) {
        await store.outboxRemove(id: change.id);
      }
    }
  }

  Future<void>? _sending;

  /// What the service refused, until whoever made the change has heard it. Any round of sending may
  /// be the one that hits it.
  final _refusals = <int, Problem>{};
  Timer? _retry;

  /// Sends what waits, oldest first, until something has to wait.
  Future<void> flush() async {
    // One after another: a second caller sends what was added meanwhile.
    while (_sending != null) {
      await _sending;
    }
    final sending = _sending = _flush();
    try {
      await sending;
    } finally {
      _sending = null;
    }
  }

  /// One round, for one account with its token.
  Future<void> _flush() async {
    final mine = _session;
    if (mine == null) return;
    final sender = api.as(mine.token);
    var changed = false;
    var stopped = false;
    // What people see waits in a record of its own, and what it takes away goes before all else.
    final before = jsonEncode(kept['see']);
    final shown = await sendShown(this);
    if (shown != null) _held = shown;
    if (identical(mine, _session) && jsonEncode(kept['see']) != before) changed = true;
    // Those that keep failing, passed by in this round, and why the last one failed.
    final passed = <int>{};
    Problem? behind;
    while (identical(mine, _session)) {
      // Read each time: one may have been removed meanwhile.
      var queued = [...(await store.outbox(account: mine.accountId)).where((c) => c.failed == null)];
      // Left by an earlier try of this app, which kept such choices here.
      for (final old in queued.where((c) => c.path == shownPath)) {
        await store.outboxRemove(id: old.id);
      }
      queued.removeWhere((c) => c.path == shownPath);
      if (passed.isNotEmpty) {
        final held = <String>{};
        for (final change in queued.where((c) => passed.contains(c.id))) {
          held.add(await _about(change));
        }
        final free = <Outgoing>[];
        for (final change in queued.where((c) => !passed.contains(c.id))) {
          if (!held.contains(await _about(change))) free.add(change);
        }
        queued = free;
      }
      final change = queued.where(_takesAway).firstOrNull ?? queued.firstOrNull;
      if (change == null || !identical(mine, _session)) break;
      try {
        final body = change.body;
        await sender.write(
          change.method == _first ? 'PUT' : change.method,
          change.path,
          body: body.isEmpty ? null : body,
          writeId: change.writeId,
        );
        _held = shown;
        await _sent(change);
        changed = true;
      } on Problem catch (p) {
        if (!identical(mine, _session)) break;
        if (p.code == 'signed_out') {
          await _end();
          return;
        }
        // Gone is what was wanted; and what was for a coaching that has ended is not said again.
        if (p.code == 'not_found' &&
            (change.method == 'DELETE' || change.path == coachSharing || change.path == coachEnd)) {
          await _sent(change);
          changed = true;
          continue;
        }
        final fault = p.code == 'internal' || p.code == 'bad_answer';
        if (fault) await store.outboxAttempt(id: change.id);
        // What takes away is never given up: until it arrives, someone sees what they should not.
        if (p.waits && !(fault && change.attempts + 1 >= _faultTries && !_takesAway(change))) {
          // It goes on being tried, once in each round.
          if (fault && change.attempts + 1 >= _faultsHeld && _takesAway(change)) {
            passed.add(change.id);
            behind = p;
            continue;
          }
          _held = p;
          stopped = true;
          break;
        }
        await _refused(change, p);
        _refusals[change.id] = p;
        changed = true;
      }
    }
    _retry?.cancel();
    if (behind != null) _held = behind;
    // While the app is open. It also tries when the app comes back into view.
    if (stopped || behind != null || shown != null) {
      _retry = Timer(waitFor(behind ?? _held ?? shown), flush);
    }
    if (changed) notifyListeners();
  }

  /// What a change is about: those about the same thing keep their order.
  Future<String> _about(Outgoing change) async {
    // What is said about one planned workout stays in its order.
    if (RegExp(r'^/v1/meets/[0-9a-f]+').firstMatch(change.path) case final meet?) return meet[0]!;
    if (change.path.startsWith('/v1/coach/')) return 'coaching ${(jsonDecode(change.body) as Map)['relation']}';
    final person = RegExp(r'^/v1/(?:blocks|follows|followers)/(.+)$').firstMatch(change.path)?[1];
    if (person == null) return change.path;
    // Blocking a trainer ends the coaching.
    final mine = await store.coachMine(account: change.account);
    return mine?.trainerId == person ? 'coaching ${mine!.relation}' : 'person $person';
  }

  /// The id of the plan a change is about.
  static String? _plan(Outgoing change) => RegExp(r'^/v1/plans/([0-9a-f]+)').firstMatch(change.path)?[1];

  Future<void> _sent(Outgoing change) async {
    await store.outboxRemove(id: change.id);
    if (change.path.startsWith('/v1/blocks/') || (_plan(change) != null && !change.path.endsWith('/use'))) lists++;
    if (_plan(change) case final plan? when change.method == 'DELETE') await store.unpublished(planId: plan);
  }

  Future<void> _refused(Outgoing change, Problem problem) async {
    await store.outboxFail(id: change.id, reason: problem.sentence);
    final plan = _plan(change);
    if (plan == null) return;
    // The id can never be published under again.
    if (change.method != 'DELETE' && !change.path.endsWith('/use') && problem.code == 'not_found') {
      await store.unpublished(planId: plan);
    }
    if (change.path.endsWith('/use')) {
      await store.setCounted(account: change.account, planId: plan, counted: false);
    }
  }

  @override
  void dispose() {
    _retry?.cancel();
    super.dispose();
  }
}
