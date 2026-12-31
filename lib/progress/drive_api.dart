/// The few requests of Google's Drive REST API the backup needs, all in the app's own folder.
/// https://developers.google.com/workspace/drive/api/guides/appdata
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class DriveRequest {
  DriveRequest(this.method, this.url, this.headers, [this.body]);
  final String method;
  final Uri url;
  final Map<String, String> headers;
  final List<int>? body;
}

class DriveResponse {
  const DriveResponse(this.status, this.body, {this.location});
  final int status;
  final List<int> body;
  final Uri? location;
}

typedef DriveSend = Future<DriveResponse> Function(DriveRequest request);

/// Why Drive said no. [permission] means Google no longer lets the app in.
class DriveError implements Exception {
  const DriveError(this.message, {this.permission = false, this.otherAccount = false});
  const DriveError.noPermission() : this('Brawno may no longer use your Google Drive.', permission: true);
  const DriveError.otherAccount()
    : this(
        'Google Drive answered for another account than this backup’s. Nothing was sent or deleted.',
        otherAccount: true,
      );
  final String message;
  final bool permission, otherAccount;

  @override
  String toString() => message;
}

/// The Google account a token is for: Drive's id of it, and its address if Google says.
typedef DriveAccount = ({String id, String? email});

/// What Drive keeps about a file, as far as it is asked for.
class DriveEntry {
  DriveEntry(Map<String, dynamic> json)
    : id = json['id'] as String,
      size = int.tryParse('${json['size']}') ?? -1,
      md5 = json['md5Checksum'] as String? ?? '',
      properties = {for (final e in (json['appProperties'] as Map? ?? {}).entries) '${e.key}': '${e.value}'};
  final String id, md5;
  final int size;
  final Map<String, String> properties;
}

const _host = 'www.googleapis.com';
const _fields = 'id,size,md5Checksum,appProperties';

class DriveApi {
  DriveApi(this._send, this._token);
  final DriveSend _send;
  final String _token;

  Future<DriveResponse> _ask(String method, Uri url, {Object? json, List<int>? bytes, int? length}) async {
    // The token goes to Google and nowhere else, whatever an answer says.
    if (url.scheme != 'https' || url.host != _host) throw const DriveError('Google answered in a way we do not know.');
    final answer = await _send(
      DriveRequest(method, url, {
        'authorization': 'Bearer $_token',
        if (json != null) 'content-type': 'application/json; charset=UTF-8',
        if (bytes != null) 'content-type': 'application/json',
        if (length != null) 'x-upload-content-type': 'application/json',
        if (length != null) 'x-upload-content-length': '$length',
      }, json != null ? utf8.encode(jsonEncode(json)) : bytes),
    );
    if (answer.status >= 200 && answer.status < 300) return answer;
    throw _error(answer);
  }

  static DriveError _error(DriveResponse answer) {
    var message = 'error ${answer.status}';
    var reason = '';
    try {
      final error = (jsonDecode(utf8.decode(answer.body)) as Map)['error'] as Map;
      message = error['message'] as String;
      reason = ((error['errors'] as List).first as Map)['reason'] as String;
    } on Object {
      // Not Google's usual shape.
    }
    if (answer.status == 401 || reason == 'insufficientPermissions') return const DriveError.noPermission();
    if (reason == 'storageQuotaExceeded') {
      return const DriveError('Your Google Drive is full. Make room in it, or get more from Google.');
    }
    return DriveError('Google says: $message');
  }

  static Map<String, dynamic> _json(DriveResponse answer) =>
      jsonDecode(utf8.decode(answer.body)) as Map<String, dynamic>;

  Uri _file(String id, [Map<String, String>? query]) => Uri.https(_host, '/drive/v3/files/$id', query);

  Future<DriveAccount> account() async {
    final url = Uri.https(_host, '/drive/v3/about', {'fields': 'user(emailAddress,permissionId)'});
    final user = _json(await _ask('GET', url))['user'] as Map<String, dynamic>;
    return (id: user['permissionId'] as String, email: user['emailAddress'] as String?);
  }

  /// Every file in the app's folder.
  Future<List<DriveEntry>> list() async {
    final found = <DriveEntry>[];
    String? page;
    do {
      final answer = _json(
        await _ask(
          'GET',
          Uri.https(_host, '/drive/v3/files', {
            'spaces': 'appDataFolder',
            'fields': 'nextPageToken,files($_fields)',
            'pageSize': '100',
            'pageToken': ?page,
          }),
        ),
      );
      found.addAll([for (final file in answer['files'] as List) DriveEntry(file as Map<String, dynamic>)]);
      page = answer['nextPageToken'] as String?;
    } while (page != null);
    return found;
  }

  /// A new file. In two requests, so that it is there whole or not at all.
  Future<DriveEntry> upload(String name, Map<String, String> properties, List<int> bytes) async {
    final begun = await _ask(
      'POST',
      Uri.https(_host, '/upload/drive/v3/files', {'uploadType': 'resumable', 'fields': _fields}),
      json: {
        'name': name,
        'parents': ['appDataFolder'],
        'appProperties': properties,
      },
      length: bytes.length,
    );
    final to = begun.location;
    if (to == null) throw const DriveError('Google answered in a way we do not know.');
    return DriveEntry(_json(await _ask('PUT', to, bytes: bytes)));
  }

  Future<void> mark(String id, Map<String, String> properties) =>
      _ask('PATCH', _file(id), json: {'appProperties': properties});

  Future<void> delete(String id) => _ask('DELETE', _file(id));

  Future<List<int>> download(String id) async => (await _ask('GET', _file(id, {'alt': 'media'}))).body;
}

/// Over HTTPS, straight from the phone to Google.
Future<DriveResponse> httpSend(DriveRequest request) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  try {
    Future<DriveResponse> run() async {
      final sent = await client.openUrl(request.method, request.url);
      sent.followRedirects = false;
      request.headers.forEach(sent.headers.set);
      if (request.body case final body?) {
        sent.contentLength = body.length;
        sent.add(body);
      }
      final answer = await sent.close();
      final body = BytesBuilder(copy: false);
      await for (final part in answer) {
        body.add(part);
        if (body.length > _mostRead) throw const DriveError('The file in Google Drive is too large.');
      }
      final location = answer.headers.value(HttpHeaders.locationHeader);
      return DriveResponse(
        answer.statusCode,
        body.takeBytes(),
        location: location == null ? null : Uri.parse(location),
      );
    }

    return await run().timeout(const Duration(minutes: 5));
  } finally {
    client.close(force: true);
  }
}

/// A little more than the largest backup.
const _mostRead = 65 * 1024 * 1024;
