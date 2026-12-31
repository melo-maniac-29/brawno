/// Google Drive's app data folder and the phone's part in it, as far as the backup asks them.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:fit_app/progress/drive_api.dart';
import 'package:fit_app/progress/drive_phone.dart';

class StoredFile {
  StoredFile(this.name, this.properties, this.bytes);
  final String name;
  final Map<String, String> properties;
  List<int> bytes;
}

class StandInDrive {
  final files = <String, StoredFile>{};

  /// Each request, as "METHOD path".
  final log = <String>[];

  /// The only token taken.
  var token = 'token-1';

  /// The request with this number, counted from the first in [log], is where the app is closed: it is
  /// not answered. With [afterDoing] Drive still does it.
  int? closeAt;
  var afterDoing = false;
  var closed = Completer<void>();

  var full = false, offline = false;

  /// What arrives is not what was sent.
  var garble = false;

  final _sessions = <String, ({String name, Map<String, String> properties})>{};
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
    return _answer(request);
  }

  DriveResponse _answer(DriveRequest request) {
    if (request.headers['authorization'] != 'Bearer $token') return _error(401, 'authError', 'Invalid Credentials');
    final url = request.url;
    final id = url.pathSegments.last;
    if (url.path == '/upload/drive/v3/files' && request.method == 'POST') {
      if (full) return _error(403, 'storageQuotaExceeded', "The user's Drive storage quota has been exceeded.");
      final meta = jsonDecode(utf8.decode(request.body!)) as Map<String, dynamic>;
      if ((meta['parents'] as List).join() != 'appDataFolder') return _error(403, 'forbidden', 'Outside the folder');
      final session = 'session-${_next++}';
      _sessions[session] = (name: meta['name'] as String, properties: Map.from(meta['appProperties'] as Map));
      return DriveResponse(200, const [], location: url.replace(queryParameters: {'upload_id': session}));
    }
    if (request.method == 'PUT') {
      final session = _sessions.remove(url.queryParameters['upload_id']);
      if (session == null) return _error(404, 'notFound', 'No such upload');
      final file = StoredFile(session.name, session.properties, [...request.body!]);
      if (garble) file.bytes = file.bytes.sublist(0, file.bytes.length ~/ 2);
      final made = 'file-${_next++}';
      files[made] = file;
      return _json(_about(made, file));
    }
    if (url.path == '/drive/v3/files') {
      if (url.queryParameters['spaces'] != 'appDataFolder') return _error(403, 'forbidden', 'Outside the folder');
      return _json({
        'files': [for (final e in files.entries) _about(e.key, e.value)],
      });
    }
    final file = files[id];
    if (file == null) return _error(404, 'notFound', 'File not found');
    switch (request.method) {
      case 'PATCH':
        final meta = jsonDecode(utf8.decode(request.body!)) as Map<String, dynamic>;
        file.properties.addAll(Map.from(meta['appProperties'] as Map));
        return _json(_about(id, file));
      case 'DELETE':
        files.remove(id);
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

  /// The token Google's library still has, which may be an old one.
  String? cached;
  var wifi = true;
  var asked = 0;
  late String folderPath;

  @override
  Future<bool> available() async => true;

  @override
  Future<String?> token({required bool ask}) async {
    if (!allowed) {
      if (!ask) return null;
      asked++;
      if (!says) return null;
      allowed = true;
    }
    return cached ??= drive.token;
  }

  @override
  Future<void> forgetToken(String token) async {
    if (cached == token) cached = null;
  }

  /// The person takes the permission away in Google's settings.
  void revoke() {
    allowed = false;
    drive.token = 'token-revoked';
  }

  @override
  Future<bool> unmetered() async => wifi;

  @override
  Future<String> name() async => model;

  @override
  Future<String> folder() async => folderPath;
}
