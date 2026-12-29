/// The online part, when the app is built with one: who is signed in, and the changes on their way.
library;

import 'dart:async';
import 'dart:convert';

import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/platform.dart';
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

/// How often a change is tried while the service itself fails, before it is given up.
const _faultTries = 20;

/// Tells its listeners when someone signs in or out, and when waiting changes are sent or given up.
class Online extends ChangeNotifier {
  Online(Uri base, {required this.google, required this.vault, Send? send}) {
    api = Api(base, token: () => _token, send: send);
  }

  late final Api api;
  final Google google;
  final Vault vault;

  String? _token, _accountId;
  var _adult = true;

  /// Goes up when lists of plans should be asked for again: signing in or out, blocking, publishing.
  var lists = 0;

  String? get accountId => _accountId;
  bool get signedIn => _accountId != null;

  /// False for someone signed in and under 18.
  bool get adult => _adult;

  /// The page behind a plan's shared link.
  String shareLink(String planId) => api.base.replace(path: '/p/$planId').toString();

  /// Reads the kept session.
  Future<void> load() async {
    try {
      final kept = await vault.read();
      if (kept == null) return;
      final json = jsonDecode(kept) as Map<String, dynamic>;
      _token = json['token'] as String;
      _accountId = json['account'] as String;
      _adult = json['adult'] as bool;
    } on Object {
      // Unreadable, as after moving to a new phone: signing in again makes a new one.
      _token = _accountId = null;
      await vault.delete();
    }
  }

  Future<void> _forget() async {
    _token = _accountId = null;
    _adult = true;
    await vault.delete();
    lists++;
    notifyListeners();
  }

  /// Runs a read. A session that has ended is forgotten, and the read is asked again without it.
  Future<T> ask<T>(Future<T> Function(Api api) read) async {
    try {
      return await read(api);
    } on Problem catch (p) {
      if (p.code != 'signed_out' || _token == null) rethrow;
      await _forget();
      return read(api);
    }
  }

  /// A Google token for signing in, or null if the person closed the picker.
  Future<String?> askGoogle() async => google.idToken(await api.nonce());

  /// [born] is needed for a new account: without it the answer is `birth_date_needed`, and the same
  /// token can be sent again with it.
  Future<void> signIn(String idToken, {({int year, int month})? born}) async {
    final session = await api.signIn(idToken, born: born);
    _token = session.token;
    try {
      _adult = (await api.me()).adult;
      _accountId = session.accountId;
      await vault.write(jsonEncode({'token': _token, 'account': _accountId, 'adult': _adult}));
    } on Object {
      _token = _accountId = null;
      rethrow;
    }
    lists++;
    notifyListeners();
  }

  /// Forgets the session and whatever was still waiting. Works offline too.
  Future<void> signOut() async {
    try {
      await api.write('DELETE', '/v1/sessions/current');
    } on Problem {
      // The token leaves this phone either way.
    }
    await _leave();
  }

  Future<void> signOutEverywhere() async {
    await api.write('DELETE', '/v1/sessions');
    await _leave();
  }

  Future<void> deleteAccount() async {
    await api.write('DELETE', '/v1/me');
    await _leave();
  }

  Future<void> _leave() async {
    _retry?.cancel();
    await store.outboxClear();
    try {
      await google.forget();
    } on Object {
      // Only which account was picked last.
    }
    await _forget();
  }

  /// The changes not yet sent, and those given up.
  Future<List<Outgoing>> waiting() async => signedIn ? store.outbox(account: _accountId!) : const [];

  Future<void> dismiss(Outgoing change) async {
    await store.outboxRemove(id: change.id);
    notifyListeners();
  }

  /// Makes a change: queues it, then tries to send everything. Throws the [Problem] if the service
  /// refuses this one at once.
  Future<Sent> change(String label, String method, String path, {Object? body}) async {
    final added = await store.outboxAdd(
      change: Outgoing(
        id: 0,
        writeId: '',
        account: _accountId ?? (throw Problem('signed_out')),
        method: method,
        path: path,
        body: body == null ? '' : (body is String ? body : jsonEncode(body)),
        label: label,
        attempts: 0,
      ),
    );
    await flush();
    final left = await waiting();
    if (_refusals.remove(added.id) case final problem?) {
      await store.outboxRemove(id: added.id);
      notifyListeners();
      throw problem;
    }
    if (!signedIn) throw Problem('signed_out');
    return left.any((c) => c.id == added.id) ? Sent.later : Sent.now;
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

  Future<void> _flush() async {
    var changed = false;
    var stopped = false;
    for (final change in await waiting()) {
      if (change.failed != null) continue;
      try {
        await api.write(
          change.method,
          change.path,
          body: change.body.isEmpty ? null : change.body,
          writeId: change.writeId,
        );
        await _sent(change);
        changed = true;
      } on Problem catch (p) {
        if (p.code == 'signed_out') {
          await _forget();
          return;
        }
        if (p.code == 'not_found' && change.method == 'DELETE') {
          // Gone is what was wanted.
          await _sent(change);
          changed = true;
          continue;
        }
        final fault = p.code == 'internal' || p.code == 'bad_answer';
        if (fault) await store.outboxAttempt(id: change.id);
        if (p.waits && !(fault && change.attempts + 1 >= _faultTries)) {
          stopped = true;
          break;
        }
        await _refused(change, p);
        _refusals[change.id] = p;
        changed = true;
      }
    }
    _retry?.cancel();
    // While the app is open. It also tries when the app comes back into view.
    if (stopped) _retry = Timer(const Duration(minutes: 1), flush);
    if (changed) notifyListeners();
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
    if (change.method == 'PUT' && problem.code == 'not_found') await store.unpublished(planId: plan);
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
