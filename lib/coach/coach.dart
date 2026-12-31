/// Personal training: what is read from the service and sent to it, for the person as a client and
/// as a trainer. The rules are in the core; this carries the texts both ways.
///
/// Every await belongs to one session: after it, nothing goes on for someone else.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:fit_app/app.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/week/week.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Null without the online part: then nothing of coaching is shown, kept or asked.
Coaching? coaching;

/// Sets [coaching] up, when the app has its online part. Without it nothing is made or opened.
Future<void> startCoaching() async {
  final part = online;
  if (part == null) return;
  coaching = await coachingIn(part, (await getApplicationSupportDirectory()).path);
}

/// Coaching over [online] with its file of clients under [folder]; null if it cannot start.
Future<Coaching?> coachingIn(Online online, String folder) async {
  final made = Coaching(online);
  try {
    await made.start(folder);
    return made;
  } on Object catch (e) {
    // The app works without it. Signing out still erases what could not be opened.
    debugPrint('coaching: $e');
    void erase() {
      final kept = Directory('$folder/coach');
      if (!online.signedIn && kept.existsSync()) kept.deleteSync(recursive: true);
    }

    online.addListener(erase);
    online.onLeave.add(() async {
      await store.coachReset();
      erase();
    });
    return null;
  }
}

/// One who is, or asks to be, your trainer.
typedef Invitation = ({String code, String trainerId, String name});

/// An open invitation of one's own.
typedef Invited = ({String code, DateTime expires});

/// The name of a queued end of coaching, before the trainer's: the phone forgets them at once.
const endLabel = 'End of coaching with ';

/// Said once, after the service ended the session with changes of a client's plan not sent.
const lostWords = 'Your sign-in ended before some changes to your clients’ plans were sent. They are lost.';

/// Said where the service has nothing of coaching yet.
const noCoaching = 'Coaching is not possible with the service yet. Nothing on your phone is lost.';

/// What ending coaching does with what the trainer has, said before it is done.
String endWords(String name) =>
    '$name sees nothing more of your training, and $name’s copy is deleted, on their phone when it is next connected. '
    'What $name wrote down elsewhere we cannot delete. Your plan stays as it is.';

/// Whose session a piece of work belongs to.
typedef _Hold = ({SignIn by, String account, bool Function() still});

class Coaching extends ChangeNotifier {
  Coaching(this.online);
  final Online online;

  /// Opens the file of clients under [folder] and starts following the session.
  Future<void> start(String folder) async {
    await Directory('$folder/coach').create(recursive: true);
    _inviting = File('$folder/coach/inviting');
    _asking = File('$folder/coach/asking');
    _lost = File('$folder/coach/lost');
    _had = File('$folder/coach/sharing');
    _week = File('$folder/coach/week');
    await store.openBook(path: '$folder/coach/clients.db');
    online.onLeave.add(_leave);
    online.addListener(_session);
    dataChanged.addListener(_data);
    _account = online.accountId;
    await load();
  }

  String? _account;

  /// Holds the account that has invited someone, so that "Clients" stays after a restart and the
  /// list is asked for until someone accepts.
  late File _inviting;
  var _invites = false;

  /// Holds the account that signed in and has not yet been told who its trainer and clients are.
  late File _asking;

  /// What the service has of the sharing, or will have before anything else, while changes of it wait.
  late File _had;

  /// Holds the coaching and the week the service has last heard of.
  late File _week;

  /// Holds that [lostWords] have still to be said.
  late File _lost;

  CoachMine? mine;
  var changes = const <CoachChange>[];
  var clients = const <CoachClient>[];
  var invitations = const <Invitation>[];
  var invited = const <Invited>[];

  /// The end of coaching is waiting to be sent.
  var ending = false;

  /// Shown under You.
  bool get hasTrainer => mine != null || invitations.isNotEmpty || ending;
  bool get isTrainer => clients.isNotEmpty || invited.isNotEmpty || _invites;

  /// Whether plan changes were lost and that has not been said.
  bool get lost => _lost.existsSync();

  void told() {
    if (lost) _lost.deleteSync();
  }

  /// Whether anything that was changed is not sent yet.
  bool get waiting => clients.any((c) => c.waiting > 0) || ending;

  @override
  void dispose() {
    _retry?.cancel();
    online.removeListener(_session);
    online.onLeave.remove(_leave);
    dataChanged.removeListener(_data);
    super.dispose();
  }

  /// Reads what the phone holds. No request.
  Future<void> load() async {
    final account = online.accountId;
    final day = dateText(today());
    if (account == null) {
      // Others' training goes with the session. What is about one's own trainer is kept for the same
      // account, and goes when another one signs in.
      if (await store.bookWipe() && !online.leaving) _lost.writeAsStringSync('');
    } else {
      await store.coachKeepOnly(account: account);
    }
    final found = account == null ? null : await store.coachMine(account: account);
    final changed = account == null ? <CoachChange>[] : await store.coachChanges(account: account, today: day);
    final held = account == null ? <CoachClient>[] : await store.bookClients(account: account);
    final queued = account == null ? false : await _queued(coachEnd);
    final invites = account != null && _inviting.existsSync() && _inviting.readAsStringSync() == account;
    if (account != online.accountId) return;
    _invites = invites;
    mine = found;
    changes = changed;
    clients = held;
    ending = queued;
    notifyListeners();
  }

  Future<bool> _queued(String path) async => (await online.waiting()).any((c) => c.failed == null && c.path == path);

  void _session() {
    if (online.accountId == _account) return;
    _account = online.accountId;
    // What the service told of another session is not this one's.
    invitations = const [];
    invited = const [];
    // Signing out erased them here; the service still has them.
    if (_account != null) _asking.writeAsStringSync(_account!);
    unawaited(load().then((_) => sync(pull: true)));
  }

  void _data() => unawaited(sync());

  Future<void> _leave() async {
    await store.coachReset();
    await store.bookWipe();
    if (_inviting.existsSync()) _inviting.deleteSync();
    if (_week.existsSync()) _week.deleteSync();
    await load();
  }

  Future<void>? _running;
  var _again = false;
  var _pullAgain = false;
  Timer? _retry;

  /// Why the last sync stopped, or null.
  Problem? problem;

  /// Sends what waits, and with [pull] first asks what is new. Nothing is asked of the service by
  /// someone who has neither a trainer nor clients here.
  Future<void> sync({bool pull = false}) {
    if (_running != null) {
      _again = true;
      _pullAgain |= pull;
      return _running!;
    }
    return _running = () async {
      var asked = pull;
      try {
        do {
          _again = false;
          _pullAgain = false;
          await _sync(asked);
          asked = _pullAgain;
        } while (_again);
      } finally {
        _running = null;
      }
    }();
  }

  Future<void> _sync(bool pull) async {
    final hold = online.adult ? online.hold() : null;
    if (hold == null) return load();
    _retry?.cancel();
    problem = null;
    try {
      await _askAfresh(hold);
      if (!hold.still()) return;
      await _client(hold, pull);
      if (hold.still()) await _trainer(hold, pull);
    } on Problem catch (p) {
      if (!hold.still()) return;
      problem = p;
      // After a day's limit, the next day.
      if (p.waits) _retry = Timer(online.waitFor(p), sync);
    } on Object catch (e) {
      debugPrint('coaching: $e');
    }
    if (hold.still()) await load();
  }

  Future<Map<String, dynamic>> _ask(
    _Hold hold,
    String method,
    String path, {
    Object? body,
    String? writeId,
    Map<String, String?> query = const {},
  }) => online.act(hold.by, method, path, body: body, writeId: writeId, query: query);

  /// Once after signing in, whether or not anything of coaching is on the phone.
  Future<void> _askAfresh(_Hold hold) async {
    if (!_asking.existsSync() || _asking.readAsStringSync() != hold.account) return;
    // An end that waits goes first, or the service would bring back what it ends.
    await online.flush();
    if (!hold.still() || await _queued(coachEnd) || !hold.still()) return;
    await _mine(hold);
    if (hold.still()) await _list(hold);
    if (!hold.still()) return;
    // An invitation not yet accepted keeps "My clients".
    if (invited.isNotEmpty) {
      _inviting.writeAsStringSync(hold.account);
      _invites = true;
    }
    _asking.deleteSync();
  }

  Future<void> _client(_Hold hold, bool pull) async {
    final account = hold.account;
    var here = await store.coachMine(account: account);
    if (!hold.still() || here == null) return;
    // A change of what is shared, or the end, goes first.
    await online.flush();
    if (!hold.still()) return;
    final waits = (await online.waiting()).any((c) => c.failed == null && c.path.startsWith('/v1/coach/'));
    if (!hold.still() || waits) return;
    try {
      if (pull) {
        await _mine(hold);
        if (!hold.still()) return;
        here = await store.coachMine(account: account);
        if (!hold.still() || here == null) return;
        final answer = await _ask(hold, 'GET', '/v1/coach/training', query: {'since': '${here.seq}'});
        if (!hold.still()) return;
        await _apply(hold, null, answer);
      }
      // Each round takes a part; what cannot be sent does not come again for ever.
      for (var round = 0; round < 100 && hold.still(); round++) {
        final day = today();
        // A new week is told once even with nothing else to say: the trainer's list cannot tell a
        // week without a workout from a phone that was never opened.
        final told = '${here.relation} ${dateText(weekStart(day))}';
        final newWeek = !_week.existsSync() || _week.readAsStringSync() != told;
        final request = await store.coachCompose(
          account: account,
          today: dateText(day),
          weekOf: dateText(weekStart(day)),
          nowMs: DateTime.now().millisecondsSinceEpoch,
          newWeek: newWeek,
        );
        if (!hold.still() || request == null) return;
        final answer = await _ask(hold, 'POST', '/v1/coach/sync', body: request);
        if (!hold.still()) return;
        await _apply(hold, request, answer);
        if (newWeek && hold.still()) _week.writeAsStringSync(told);
      }
    } on Problem catch (p) {
      // It has ended.
      if (p.code != 'not_found' || !hold.still()) rethrow;
      await _mine(hold);
    }
  }

  Future<void> _apply(_Hold hold, String? request, Map<String, dynamic> answer) async {
    final changed = await store.coachApply(
      account: hold.account,
      request: request,
      answer: jsonEncode(answer),
      today: dateText(today()),
      nowMs: DateTime.now().millisecondsSinceEpoch,
    );
    if (changed && hold.still()) dataChanged.value++;
  }

  /// Asks who the trainer is and who has invited.
  Future<void> _mine(_Hold hold) async {
    final answer = await _ask(hold, 'GET', '/v1/coach');
    if (!hold.still()) return;
    invitations = [
      for (final i in answer['invites'] as List)
        (
          code: i['code'] as String,
          trainerId: (i['from'] as Map)['id'] as String,
          name: (i['from'] as Map)['name'] as String,
        ),
    ];
    // What waits for a coaching that has ended is not sent.
    await online.dropSharing(hold.account, keep: (answer['trainer'] as Map?)?['relation'] as String?);
    // An end that waits to be sent holds here already.
    if (await _queued(coachEnd)) answer.remove('trainer');
    if (!hold.still()) return;
    await store.coachMineSet(account: hold.account, mine: jsonEncode(answer));
    if (hold.still()) await load();
  }

  Future<void> _trainer(_Hold hold, bool pull) async {
    final held = await store.bookClients(account: hold.account);
    if (!hold.still()) return;
    if (pull && (held.isNotEmpty || _invites)) await _list(hold);
    if (!hold.still()) return;
    for (final client in await store.bookClients(account: hold.account)) {
      if (client.waiting > 0 && hold.still()) await _send(hold, client.relation, client.account);
    }
  }

  /// Sends the changes of one client's plan.
  Future<void> _send(_Hold hold, String relation, String client) async {
    for (var round = 0; round < 10 && hold.still(); round++) {
      final request = await store.bookCompose(account: hold.account, relation: relation);
      if (!hold.still() || request == null) return;
      final Map<String, dynamic> answer;
      try {
        answer = await _ask(hold, 'PUT', '/v1/clients/$client/plan', body: request);
      } on Problem catch (p) {
        if (p.code != 'not_found' || !hold.still()) rethrow;
        return _list(hold);
      }
      if (!hold.still()) return;
      await store.bookApplyTraining(
        account: hold.account,
        relation: relation,
        request: request,
        answer: jsonEncode(answer),
      );
    }
  }

  /// Every page of the clients, and the invitations still open.
  Future<void> _list(_Hold hold) async {
    final pages = <String>[];
    final faces = <String, String>{};
    String? cursor;
    do {
      final page = await _ask(hold, 'GET', '/v1/clients', query: {'cursor': cursor});
      if (!hold.still()) return;
      pages.add(jsonEncode(page));
      for (final item in page['items'] as List) {
        if (item case {'person': {'id': final String id, 'avatar': final String avatar}} when avatar.isNotEmpty) {
          faces[id] = avatar;
        }
      }
      cursor = page['next'] as String?;
    } while (cursor != null);
    await store.bookSaveClients(account: hold.account, pages: pages);
    // The book keeps no avatars: they stand beside the sign-in, and go with it.
    await online.keep(hold.by, 'faces', faces);
    if (!hold.still()) return;
    final open = await _ask(hold, 'GET', '/v1/coach/invites');
    if (!hold.still()) return;
    invited = [
      for (final i in open['items'] as List)
        (code: i['code'] as String, expires: DateTime.fromMillisecondsSinceEpoch(i['expires_at'] as int)),
    ];
    await load();
  }

  /// What the pages ask for when they are opened: the person's trainer and invitations, and the
  /// clients. Throws the [Problem].
  Future<void> refresh() async {
    final hold = online.hold();
    if (hold == null) return load();
    if (!online.adult) return;
    await _mine(hold);
    if (hold.still()) await _list(hold);
    if (hold.still()) await sync(pull: true);
  }

  /// A client's page: what waits is sent, then their training is read. Throws the [Problem].
  Future<void> open(CoachClient client) async {
    final hold = online.hold();
    if (hold == null) return;
    await _send(hold, client.relation, client.account);
    if (!hold.still()) return;
    final (since, after) = await store.bookCursors(account: hold.account, relation: client.relation);
    if (!hold.still()) return;
    final path = '/v1/clients/${client.account}';
    final training = await _ask(hold, 'GET', '$path/training', query: {'since': '$since'});
    if (!hold.still()) return;
    await store.bookApplyTraining(account: hold.account, relation: client.relation, answer: jsonEncode(training));
    var from = after;
    while (hold.still()) {
      final log = await _ask(hold, 'GET', '$path/workouts', query: {'after': '$from'});
      if (!hold.still()) return;
      final more = await store.bookApplyLog(account: hold.account, relation: client.relation, answer: jsonEncode(log));
      from = log['after'] as int;
      if (!more) break;
    }
    if (hold.still()) await load();
  }

  _Hold _need() => online.hold() ?? (throw Problem('signed_out'));

  /// Who a code is from, before anything is accepted.
  Future<Invitation> preview(String code) async {
    final hold = _need();
    final answer = await _ask(hold, 'POST', '/v1/coach/preview', body: {'code': code}, writeId: newWriteId());
    final from = answer['from'] as Map;
    return (code: answer['code'] as String, trainerId: from['id'] as String, name: from['name'] as String);
  }

  Future<void> accept(String code, {required bool history, required bool weight, required bool notes}) async {
    final hold = _need();
    final answer = await _ask(
      hold,
      'POST',
      '/v1/coach/accept',
      writeId: newWriteId(),
      body: {
        'code': code,
        'from_ms': today().millisecondsSinceEpoch,
        'history': history,
        'weight': weight,
        'notes': notes,
      },
    );
    if (!hold.still()) return;
    invitations = [...invitations.where((i) => i.code != code)];
    await store.coachMineSet(account: hold.account, mine: jsonEncode(answer));
    if (!hold.still()) return;
    await load();
    unawaited(sync());
  }

  Future<void> decline(String code) async {
    final hold = _need();
    await _ask(hold, 'DELETE', '/v1/coach/invites/$code', writeId: newWriteId());
    if (!hold.still()) return;
    invitations = [...invitations.where((i) => i.code != code)];
    invited = [...invited.where((i) => i.code != code)];
    notifyListeners();
  }

  /// Changes what is shared. Without internet it waits, and nothing is sent to the trainer until it
  /// has gone.
  Future<Sent> share({required bool history, required bool weight, required bool notes}) async {
    final hold = _need();
    final here = mine!;
    final waiting = [...(await online.waiting()).where((c) => c.failed == null && c.path == coachSharing)];
    var had = [here.history, here.weight, here.notes];
    if (waiting.isNotEmpty && _had.existsSync()) had = (jsonDecode(_had.readAsStringSync()) as List).cast();
    final wanted = [history, weight, notes];
    // What the service has and is to keep. It goes ahead of everything, and by itself, so that neither
    // the day's limit nor something shared anew can hold it back.
    final less = [for (var i = 0; i < 3; i++) had[i] && wanted[i]];
    final takes = waiting.isNotEmpty || !listEquals(less, had);
    for (final change in waiting) {
      await store.outboxRemove(id: change.id);
    }
    _had.writeAsStringSync(jsonEncode(takes ? less : had));
    Future<Sent> send(String label, List<bool> on) => online.change(
      label,
      'PUT',
      coachSharing,
      body: {'relation': here.relation, 'history': on[0], 'weight': on[1], 'notes': on[2]},
      account: hold.account,
    );
    var sent = Sent.now;
    if (takes) sent = await send(lessLabel, less);
    if (hold.still() && (!takes || !listEquals(wanted, less))) sent = await send('What your trainer sees', wanted);
    if (!hold.still()) return sent;
    await store.coachMineSet(
      account: hold.account,
      mine: jsonEncode({
        'trainer': {
          'relation': here.relation,
          'person': {'id': here.trainerId, 'name': here.name},
          'from_ms': here.fromMs,
          'sharing': {'history': history, 'weight': weight, 'notes': notes},
        },
        'invites': <Object>[],
      }),
    );
    if (!hold.still()) return sent;
    await load();
    unawaited(sync());
    return sent;
  }

  /// Ends coaching. It holds on this phone at once, and reaches the service when it can.
  Future<Sent> end() async {
    final hold = _need();
    final sent = await online.change(
      '$endLabel${mine!.name}',
      'POST',
      coachEnd,
      body: {'relation': mine!.relation},
      account: hold.account,
    );
    if (!hold.still()) return sent;
    await store.coachReset();
    await load();
    return sent;
  }

  /// A code for one person, 7 days long.
  Future<Invited> invite() async {
    final hold = _need();
    final answer = await _ask(hold, 'POST', '/v1/coach/invites', body: <String, Object>{}, writeId: newWriteId());
    final made = (
      code: answer['code'] as String,
      expires: DateTime.fromMillisecondsSinceEpoch(answer['expires_at'] as int),
    );
    if (hold.still()) {
      invited = [made, ...invited.where((i) => i.code != made.code)];
      _inviting.writeAsStringSync(hold.account);
      _invites = true;
      notifyListeners();
    }
    return made;
  }

  /// The trainer ends it. The copy here goes too.
  Future<void> drop(CoachClient client) async {
    final hold = _need();
    try {
      await _ask(hold, 'DELETE', '/v1/clients/${client.account}', writeId: newWriteId());
    } on Problem catch (p) {
      // Gone is what was wanted.
      if (p.code != 'not_found') rethrow;
    }
    if (!hold.still()) return;
    await store.bookForget(account: hold.account, relation: client.relation);
    await load();
  }

  /// Sends a change of a client's plan that was just made on this phone.
  Future<void> changed() async {
    await load();
    unawaited(sync());
  }

  Future<void> seen(CoachChange change) async {
    await store.coachSeen(key: change.key, version: change.version);
    await load();
  }

  /// False where the change asked about is no longer the latest, on this phone or, when it could
  /// be sent, at the service.
  Future<bool> ask(CoachChange change, bool ask) async {
    final taken = await store.coachAsk(key: change.key, ask: ask, version: change.version);
    await load();
    if (!taken) return false;
    await sync();
    return !ask || changes.any((c) => c.key == change.key && c.asked);
  }

  static String newWriteId() {
    final random = Random.secure();
    return [for (var i = 0; i < 16; i++) random.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
  }
}
