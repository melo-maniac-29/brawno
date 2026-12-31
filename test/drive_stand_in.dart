/// Google Drive's app data folder and the phone's part in it, as far as the backup asks them.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:fit_app/progress/drive_api.dart';
import 'package:fit_app/progress/drive_phone.dart';

class StoredFile {
  StoredFile(this.name, this.properties, this.bytes, {this.owner = 'a'});

  /// The account whose folder it is in.
  final String owner;
  final String name;
  final Map<String, String> properties;
  List<int> bytes;
}

class StandInDrive {
  final files = <String, StoredFile>{};

  /// Each request, as "METHOD path".
  final log = <String>[];

  /// Whether Google leaves the address out of what it says about the account.
  var hideEmail = false;

  /// The only token taken. That of another account than "a" has its name after a colon.
  var token = 'token-1';

  /// The request with this number, counted from the first in [log], is where the app is closed: it is
  /// not answered. With [afterDoing] Drive still does it.
  int? closeAt;
  var afterDoing = false;
  var closed = Completer<void>();

  var full = false, offline = false;

  /// So many requests from now are answered with [busyWith].
  var busy = 0;
  (int, String) busyWith = (503, 'backendError');

  /// A file to be deleted turns out to be gone already.
  var goneOnDelete = false;

  /// What arrives is not what was sent.
  var garble = false;

  final _sessions = <String, ({String name, Map<String, String> properties, String owner})>{};
  var _next = 0;

  Future<DriveResponse> send(DriveRequest request) async {
    if (offline) throw const SocketException('offline');
    if (request.url.scheme != 'https' || request.url.host != 'www.googleapis.com') {
      throw StateError('not Google: ${request.url.host}');
    }
    final number = log.length;
    log.add('${request.method} ${request.url.path}');
    if (number == closeAt) {
      if (afterDoing) _answer(request);
      closed.complete();
      return Completer<DriveResponse>().future;
    }
    if (busy > 0) {
      busy--;
      return _error(busyWith.$1, busyWith.$2, 'Google’s own words');
    }
    return _answer(request);
  }

  DriveResponse _answer(DriveRequest request) {
    final given = (request.headers['authorization'] ?? '').replaceFirst('Bearer ', '').split(':');
    if (given.first != token) return _error(401, 'authError', 'Invalid Credentials');
    final who = given.length > 1 ? given[1] : 'a';
    final url = request.url;
    if (url.path == '/drive/v3/about') {
      return _json({
        'user': {'permissionId': 'id-$who', if (!hideEmail) 'emailAddress': '$who@example.com'},
      });
    }
    final id = url.pathSegments.last;
    if (url.path == '/upload/drive/v3/files' && request.method == 'POST') {
      if (full) return _error(403, 'storageQuotaExceeded', "The user's Drive storage quota has been exceeded.");
      final meta = jsonDecode(utf8.decode(request.body!)) as Map<String, dynamic>;
      if ((meta['parents'] as List).join() != 'appDataFolder') return _error(403, 'forbidden', 'Outside the folder');
      final session = 'session-${_next++}';
      _sessions[session] = (
        name: meta['name'] as String,
        properties: Map.from(meta['appProperties'] as Map),
        owner: who,
      );
      return DriveResponse(200, const [], location: url.replace(queryParameters: {'upload_id': session}));
    }
    if (request.method == 'PUT') {
      final session = _sessions.remove(url.queryParameters['upload_id']);
      if (session == null) return _error(404, 'notFound', 'No such upload');
      final file = StoredFile(session.name, session.properties, [...request.body!], owner: session.owner);
      if (garble) file.bytes = file.bytes.sublist(0, file.bytes.length ~/ 2);
      final made = 'file-${_next++}';
      files[made] = file;
      return _json(_about(made, file));
    }
    if (url.path == '/drive/v3/files') {
      if (url.queryParameters['spaces'] != 'appDataFolder') return _error(403, 'forbidden', 'Outside the folder');
      return _json({
        'files': [
          for (final e in files.entries)
            if (e.value.owner == who) _about(e.key, e.value),
        ],
      });
    }
    final file = files[id];
    if (file == null || file.owner != who) return _error(404, 'notFound', 'File not found');
    switch (request.method) {
      case 'PATCH':
        final meta = jsonDecode(utf8.decode(request.body!)) as Map<String, dynamic>;
        file.properties.addAll(Map.from(meta['appProperties'] as Map));
        return _json(_about(id, file));
      case 'DELETE':
        files.remove(id);
        if (goneOnDelete) return _error(404, 'notFound', 'File not found');
        return const DriveResponse(204, []);
      default:
        return DriveResponse(200, file.bytes);
    }
  }

  Map<String, Object> _about(String id, StoredFile file) => {
    'id': id,
    'name': file.name,
    'size': '${file.bytes.length}',
    'md5Checksum': '${md5.convert(file.bytes)}',
    'appProperties': file.properties,
  };

  DriveResponse _json(Object body) => DriveResponse(200, utf8.encode(jsonEncode(body)));

  DriveResponse _error(int status, String reason, String message) => DriveResponse(
    status,
    utf8.encode(
      jsonEncode({
        'error': {
          'code': status,
          'message': message,
          'errors': [
            {'reason': reason},
          ],
        },
      }),
    ),
  );
}

class StandInPhone implements DrivePhone {
  StandInPhone(this.drive, {this.model = 'Pixel 8'});
  final StandInDrive drive;
  final String model;

  /// Whether Google lets the app in without asking; [says] is what the person answers when asked.
  var allowed = false, says = true;

  /// The account signed in to Brawno, which Google takes when none is named, and the one the person
  /// picks when asked which. Signed out, Google would have to ask.
  var account = 'a', picks = 'a', signedOut = false;

  /// The tokens Google's library still has, which may be old ones.
  final cached = <String, String>{};
  var asked = 0;
  late String folderPath;

  /// What Google's part answers with instead of a token.
  Object? fails;

  /// Google's part never answers.
  var silent = false;

  @override
  Future<bool> available() async => true;

  @override
  Future<String?> token({required bool ask, String? account, bool choose = false}) async {
    if (fails case final error?) throw error;
    if (silent) return Completer<String?>().future;
    if (choose || !allowed || (account == null && signedOut)) {
      if (!ask) return null;
      asked++;
      if (!says) return null;
      allowed = true;
    }
    final who = choose ? picks : account?.split('@').first ?? this.account;
    return cached[who] ??= who == 'a' ? drive.token : '${drive.token}:$who';
  }

  @override
  Future<void> forgetToken(String token) async {
    cached.removeWhere((_, kept) => kept == token);
  }

  /// The person takes the permission away in Google's settings.
  void revoke() {
    allowed = false;
    drive.token = 'token-revoked';
  }

  @override
  Future<String> name() async => model;

  @override
  Future<String> folder() async => folderPath;
}
