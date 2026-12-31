/// Backup to the person's own Google Drive, in the hidden folder only this app can open. Straight
/// from the phone to Google: our service never hears of it, and no account with us is needed.
///
/// Everything it has to remember is one small file that never leaves the phone, so the app may be
/// closed between any two steps. Each phone tidies up only its own files, and only after a newer one
/// has arrived whole.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:fit_app/progress/drive_api.dart';
import 'package:fit_app/progress/drive_phone.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Of how many days the newest backup of a phone stays in Drive.
const _days = 3;

/// A failed attempt is not made again sooner by itself.
const _again = Duration(hours: 1);

/// One backup in Drive.
class DriveFile {
  DriveFile._(this._entry, String mine) : thisPhone = _entry.properties['phone'] == mine;
  final DriveEntry _entry;
  final bool thisPhone;

  /// What the phone that made it is called.
  String get phone => _entry.properties['name'] ?? 'Another phone';
  int get madeMs => int.tryParse(_entry.properties['made'] ?? '') ?? 0;
  int get workouts => int.tryParse(_entry.properties['workouts'] ?? '') ?? 0;
}

class DriveBackup extends ChangeNotifier {
  DriveBackup(
    this.phone, {
    this.send = httpSend,
    DateTime Function()? now,
    this.retryAfter = const Duration(seconds: 1),
    this.answerWithin = const Duration(seconds: 30),
  }) : now = now ?? DateTime.now;

  /// How long to wait before asking a busy Drive again, and how long for Google's services.
  final Duration retryAfter, answerWithin;

  final DrivePhone phone;
  final DriveSend send;
  final DateTime Function() now;

  var _on = false, _deleting = false, _needsPermission = false;

  /// Older files of this phone are still to be taken away.
  var _untidy = false;
  int? _lastMs, _failingSinceMs, _triedMs;
  String? _lastId, _hash, _problem, _notice;
  var _id = '';
  List<DriveFile> _found = const [];

  /// The account chosen for the backup, and the one chosen only to bring one back while it is off.
  DriveAccount? _account, _browsing;
  late File _state;
  Future<void> _tail = Future.value(), _saved = Future.value();

  bool get on => _on;

  /// The address of the account the backups go to, where Google says it.
  String? get email => _account?.email;

  /// What the page has to say about a delete that was given up.
  String? get notice => _notice;

  /// The address of the account [files] last listed.
  String? get listedEmail => (_browsing ?? _account)?.email;

  /// The files are to be deleted, and are not all gone yet.
  bool get deleting => _deleting;
  bool get needsPermission => _needsPermission;

  /// When the newest backup of this phone was made.
  int? get lastMs => _lastMs;

  /// Since when it has not worked, or null.
  int? get failingSinceMs => _failingSinceMs;

  /// Why it did not work the last time, in words for the page.
  String? get problem => _problem;

  /// What was in Drive when it was last looked at, newest first.
  List<DriveFile> get found => _found;

  Future<void> load() async {
    _state = File('${await phone.folder()}/drive.json');
    try {
      final kept = jsonDecode(await _state.readAsString()) as Map<String, dynamic>;
      _id = kept['id'] as String;
      _on = kept['on'] as bool;
      _deleting = kept['deleting'] as bool;
      _needsPermission = kept['needsPermission'] as bool;
      _lastMs = kept['lastMs'] as int?;
      _lastId = kept['lastId'] as String?;
      _hash = kept['hash'] as String?;
      _untidy = kept['untidy'] as bool;
      _failingSinceMs = kept['failingSinceMs'] as int?;
      _triedMs = kept['triedMs'] as int?;
      _problem = kept['problem'] as String?;
      _notice = kept['notice'] as String?;
      if (kept['account'] case final String account) _account = (id: account, email: kept['email'] as String?);
    } on Object {
      // Nothing kept yet, or unreadable: off, under a new id, so no file of another is touched.
      final random = Random.secure();
      _id = List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    }
  }

  /// One after another: turning it off saves at once, beside what the queue is doing, and both go
  /// through the same spare file.
  Future<void> _save() {
    final result = _saved.then((_) => _write());
    _saved = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<void> _write() async {
    final temp = File('${_state.path}.tmp');
    await temp.writeAsString(
      jsonEncode({
        'id': _id,
        'on': _on,
        'deleting': _deleting,
        'needsPermission': _needsPermission,
        'lastMs': _lastMs,
        'lastId': _lastId,
        'hash': _hash,
        'untidy': _untidy,
        'failingSinceMs': _failingSinceMs,
        'triedMs': _triedMs,
        'problem': _problem,
        'notice': _notice,
        'account': _account?.id,
        'email': _account?.email,
      }),
      flush: true,
    );
    await temp.rename(_state.path);
    notifyListeners();
  }

  /// One thing at a time, in the order asked.
  Future<T> _queue<T>(Future<T> Function() work) {
    final result = _tail.then((_) => work());
    _tail = result.then((_) {}, onError: (_) {});
    return result;
  }

  int get _now => now().millisecondsSinceEpoch;

  /// Asks which Google account, then backs up to it at once: to turn it on, and to choose another.
  /// False if the person closed Google's question.
  Future<bool> turnOn() => _queue(() async {
    final account = await _choose();
    if (account == null) return false;
    _notice = null;
    if (account.id != _account?.id) {
      if (_deleting) _giveUpDeleting();
      // What the phone knows was of the other account. Its files stay there.
      _lastMs = _lastId = _hash = null;
      _untidy = false;
      _found = const [];
    }
    _account = account;
    _browsing = null;
    _on = true;
    _deleting = false;
    _clearTrouble();
    await _save();
    await _backUp(always: true);
    return true;
  });

  /// The account the person picks, or null if they close the question. Throws a [StateError].
  Future<DriveAccount?> _choose() async {
    try {
      final token = await _token(ask: true, choose: true);
      return token == null ? null : await DriveApi(send, token, retryAfter: retryAfter).account();
    } on Object catch (error) {
      throw StateError(_words(error));
    }
  }

  /// The waiting delete was for one account. It never becomes another's.
  void _giveUpDeleting() {
    final whose = _account?.email;
    _deleting = false;
    _notice =
        'The backups in ${whose ?? 'the Google Drive used before'} were not deleted. Delete them in Google Drive: '
        'Settings, Manage apps.';
  }

  Future<void> turnOff({required bool delete}) async {
    _on = false;
    _notice = null;
    _deleting = delete;
    _clearTrouble();
    await _save();
    await _queue(_delete);
  }

  /// Asks Google again after the permission was taken away, for the same account.
  Future<bool> allow() => _queue(() async {
    try {
      if (await _token(ask: true, account: _account?.email) == null) return false;
    } on PlatformException catch (error) {
      throw StateError(_words(error));
    }
    _clearTrouble();
    await _save();
    if (_on) await _backUp(always: true);
    return true;
  });

  /// The button: now, whether it is due or not.
  Future<void> backUpNow() => _queue(() => _backUp(always: true));

  /// Failed within the last hour: not again by itself yet.
  bool get _pausing {
    final tried = _triedMs, now = _now;
    return _failingSinceMs != null && tried != null && tried <= now && now - tried < _again.inMilliseconds;
  }

  /// Called when a workout ends and when the app is left: only when something changed and never
  /// during a workout, on any connection, as many people have no Wi‑Fi. Leaving the app backs up once
  /// a day at most; the end of a workout does not wait for that.
  Future<void> runIfDue({bool workoutEnded = false}) => _queue(() async {
    if (!_pausing) await _delete();
    if (!_on) return;
    if (_untidy) await _finishTidying();
    final last = _lastMs, now = _now;
    if (!workoutEnded && last != null && last <= now && _sameDay(last, now)) return;
    if (_pausing) return;
    if (await store.activeWorkout() != null) return;
    await _backUp(always: false);
  });

  static bool _sameDay(int a, int b) {
    final (first, second) = (DateTime.fromMillisecondsSinceEpoch(a), DateTime.fromMillisecondsSinceEpoch(b));
    return first.year == second.year && first.month == second.month && first.day == second.day;
  }

  void _clearTrouble() {
    _needsPermission = false;
    _failingSinceMs = null;
    _triedMs = null;
    _problem = null;
  }

  /// A token from Google's services. A question on the screen gets ten times as long as they do.
  Future<String?> _token({required bool ask, String? account, bool choose = false}) =>
      phone.token(ask: ask, account: account, choose: choose).timeout(ask ? answerWithin * 10 : answerWithin);

  /// Runs [work] with a token of [account], once more with a new one if Drive no longer takes the
  /// first. Nothing is run if Drive answers for another account.
  Future<T> _with<T>(DriveAccount? account, Future<T> Function(DriveApi api) work, {bool ask = false}) async {
    if (account == null) throw const DriveError.noPermission();
    for (var first = true; ; first = false) {
      final token = await _token(ask: ask, account: account.email);
      if (token == null) throw const DriveError.noPermission();
      final api = DriveApi(send, token, retryAfter: retryAfter);
      try {
        if ((await api.account()).id != account.id) throw const DriveError.otherAccount();
        return await work(api);
      } on DriveError catch (error) {
        if (!error.permission) rethrow;
        await phone.forgetToken(token).timeout(answerWithin);
        if (!first) rethrow;
      }
    }
  }

  static const _noConnection = 'No connection to Google. Brawno tries again.';

  static String _words(Object error) => switch (error) {
    DriveError() => error.message,
    PlatformException(code: 'offline') => _noConnection,
    PlatformException() => error.message ?? 'That did not work. Try again.',
    SocketException() || HandshakeException() || HttpException() => _noConnection,
    TimeoutException() => 'Google did not answer. Brawno tries again.',
    _ => 'The backup did not work.',
  };

  Future<void> _fail(Object error) async {
    _failingSinceMs ??= _now;
    _triedMs = _now;
    _needsPermission = error is DriveError && error.permission;
    _problem = _needsPermission ? null : _words(error);
    await _save();
  }

  /// Uploads what the phone holds. With [always] also when Drive has it already.
  Future<void> _backUp({required bool always}) async {
    if (!_on) return;
    try {
      final made = _now;
      final json = await store.writeBackup(nowMs: made);
      final holds = await store.lookAtBackup(json: json);
      // An app with nothing in it has nothing to say about a backup.
      if (holds.workouts + holds.routines + holds.weeks + holds.exercises + holds.bodyWeights == 0) return;
      final hash = '${sha256.convert(utf8.encode(json.replaceFirst('"made_ms":$made', '')))}';
      if (!always && hash == _hash) return;
      _triedMs = made;
      final bytes = utf8.encode(json);
      final sum = '${md5.convert(bytes)}';
      final id = await _with(_account, (api) async {
        final file = await api.upload('brawno-$made.json', {
          'phone': _id,
          'name': _short(await phone.name()),
          'made': '$made',
          'workouts': '${holds.workouts}',
          'hash': hash,
        }, bytes);
        if (file.md5 != sum || file.size != bytes.length) {
          await api.delete(file.id);
          throw const DriveError('Google Drive did not keep the file as it was sent.');
        }
        // Only now does it count among those kept.
        await api.mark(file.id, {'checked': '1'});
        return file.id;
      });
      _lastMs = made;
      _lastId = id;
      _hash = hash;
      _untidy = true;
      _clearTrouble();
      await _save();
      await _finishTidying();
    } on Object catch (error) {
      await _fail(error);
    }
  }

  Future<void> _finishTidying() async {
    final newest = _lastId;
    if (newest == null) return;
    try {
      await _with(_account, (api) => _tidy(api, newest));
      _untidy = false;
      await _save();
    } on Object {
      // The new one is safe. What is left over goes the next time.
    }
  }

  /// Of this phone's files, keeps the newest checked one of each of the last [_days] days that have
  /// one, so that several backups on one day push out no earlier day. [newest] stays whatever the
  /// clock said when it was made.
  Future<void> _tidy(DriveApi api, String newest) async {
    int made(DriveEntry file) => int.tryParse(file.properties['made'] ?? '') ?? 0;
    final mine = [
      for (final file in await api.list())
        if (file.properties['phone'] == _id) file,
    ]..sort((a, b) => made(b) - made(a));
    final kept = <DateTime, String>{};
    for (final file in mine) {
      if (file.properties['checked'] != '1') continue;
      final when = DateTime.fromMillisecondsSinceEpoch(made(file));
      final day = DateTime(when.year, when.month, when.day);
      // Two made in the same moment sort either way round.
      if (kept.containsKey(day)) {
        if (file.id == newest) kept[day] = newest;
      } else if (kept.length < _days) {
        kept[day] = file.id;
      }
    }
    final stay = {newest, ...kept.values};
    for (final file in mine) {
      if (!stay.contains(file.id)) await api.delete(file.id);
    }
  }

  /// Drive takes 124 bytes for a property and its name together.
  static String _short(String name) {
    var short = name;
    while (utf8.encode(short).length > 100) {
      short = String.fromCharCodes(short.runes.take(short.runes.length - 1));
    }
    return short;
  }

  /// Deletes every backup in Drive, of all phones, if that was asked for and is not done.
  Future<void> _delete() async {
    if (!_deleting) return;
    try {
      await _with(_account, (api) async {
        for (final file in await api.list()) {
          await api.delete(file.id);
        }
      });
      _deleting = false;
      _lastMs = _lastId = _hash = null;
      _found = const [];
      _clearTrouble();
      await _save();
    } on Object catch (error) {
      if (error is DriveError && error.otherAccount) {
        _giveUpDeleting();
        _clearTrouble();
        await _save();
      } else {
        await _fail(error);
      }
    }
  }

  Future<List<DriveFile>> _list(DriveAccount? account, {required bool ask}) async {
    final entries = await _with(account, (api) => api.list(), ask: ask);
    _found = [for (final entry in entries) DriveFile._(entry, _id)]..sort((a, b) => b.madeMs - a.madeMs);
    if (account?.id == _account?.id) {
      // Deleted somewhere else: then there is no last backup, and the next one is made again.
      if (_lastId != null && !entries.any((e) => e.id == _lastId)) _lastMs = _lastId = _hash = null;
      _needsPermission = false;
    }
    await _save();
    return _found;
  }

  /// The backups of every phone, newest first. With the backup off it asks which account, and gives
  /// null if the person closes that. Throws a [StateError].
  Future<List<DriveFile>?> files() => _queue(() async {
    _browsing = _on ? null : await _choose();
    if (!_on && _browsing == null) return null;
    try {
      return await _list(_browsing ?? _account, ask: true);
    } on Object catch (error) {
      throw StateError(_words(error));
    }
  });

  /// What the page does when it opens: finds out what is there and whether Google still lets the
  /// app in. Never asks anything.
  Future<void> look() => _queue(() async {
    if (!_on) return;
    try {
      await _list(_account, ask: false);
    } on DriveError catch (error) {
      await _fail(error);
    } on Object {
      // No connection: the page shows what the phone knows.
    }
  });

  /// The text of one backup, only if it is whole. Throws a [StateError].
  Future<String> download(DriveFile file) => _queue(() async {
    try {
      final bytes = await _with(_browsing ?? _account, (api) => api.download(file._entry.id), ask: true);
      if (bytes.length != file._entry.size || '${md5.convert(bytes)}' != file._entry.md5) {
        throw const DriveError('The file did not arrive whole. Try again.');
      }
      return utf8.decode(bytes);
    } on Object catch (error) {
      throw StateError(error is FormatException ? 'This backup is broken. Choose another.' : _words(error));
    }
  });
}

/// Null where there is no Drive backup: a build without the online part, or a phone without Google's
/// services. Then no page shows anything of it.
DriveBackup? driveBackup;
