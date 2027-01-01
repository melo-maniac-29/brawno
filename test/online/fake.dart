/// Stand-ins for the phone and the service, for tests only.
library;

import 'dart:convert';
import 'dart:io';

import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/platform.dart';

class FakeGoogle implements Google {
  String? token = 'google-token';
  final nonces = <String>[];
  var forgotten = 0;

  /// What the phone says instead of a token, when it cannot.
  Object? fails;

  @override
  Future<String?> idToken(String nonce) async {
    nonces.add(nonce);
    if (fails != null) throw fails!;
    return token;
  }

  @override
  Future<void> forget() async => forgotten++;
}

class FakeVault implements Vault {
  String? text;

  @override
  Future<String?> read() async => text;

  @override
  Future<void> write(String value) async => text = value;

  @override
  Future<void> delete() async => text = null;
}

typedef Asked = ({String method, String path, Map<String, String> query, Map<String, String> headers, Object? body});

/// A service of fixed answers: by "METHOD /path", a body (status 200), a `(status, body)` pair, or a
/// function of the request giving either. A [Future] of one of these makes the request hang.
class FakeService {
  final answers = <String, Object?>{};
  final asked = <Asked>[];
  var offline = false;

  List<String> get requests => [for (final a in asked) '${a.method} ${a.path}'];

  Future<Answer> send(String method, Uri url, Map<String, String> headers, String? body) async {
    if (offline) throw const SocketException('offline');
    final request = (
      method: method,
      path: url.path,
      query: url.queryParameters,
      headers: headers,
      body: body == null ? null : jsonDecode(body) as Object?,
    );
    asked.add(request);
    final key = '$method ${url.path}';
    var answer = answers.containsKey(key) ? answers[key] : error(404, 'not_found');
    if (answer is Object? Function(Asked)) answer = answer(request);
    if (answer is Future) answer = await answer;
    final (status, json) = answer is (int, Object?) ? answer : (200, answer);
    return (status: status, body: json == null ? '' : jsonEncode(json));
  }

  static (int, Object?) error(int status, String code, {int? retryAt}) => (
    status,
    {
      'error': {'code': code, 'message': 'No', 'retry_at': ?retryAt},
    },
  );

  static const myId = 'a0000000000000000000000000000000';

  static Map<String, Object?> me({bool adult = true, String name = 'Me', String? handle = 'me_myself'}) => {
    'id': myId,
    'handle': handle,
    'name': name,
    'line': '',
    'town': '',
    'links': <Object>[],
    'adult': adult,
    'tier': 'free',
    'version': 1,
  };

  /// Answers what signing in asks.
  void signsIn({bool adult = true}) => answers.addAll({
    'POST /v1/nonces': {'nonce': 'n1'},
    'POST /v1/sessions': {'token': 'session-token', 'expires_at': 0, 'account_id': myId},
    'GET /v1/me': me(adult: adult),
  });
}

Online fakeOnline(
  FakeService service, {
  FakeVault? vault,
  FakeGoogle? google,
  DateTime Function() now = DateTime.now,
}) => Online(
  Uri.parse('https://service.test'),
  google: google ?? FakeGoogle(),
  vault: vault ?? FakeVault(),
  send: service.send,
  now: now,
);

/// Signed in already, without asking the service anything.
Future<Online> signedIn(FakeService service, {bool adult = true}) async {
  final vault = FakeVault()..text = jsonEncode({'token': 'session-token', 'account': FakeService.myId, 'adult': adult});
  final online = fakeOnline(service, vault: vault);
  await online.load();
  return online;
}

/// Signed in once on this phone and not now: the service ended it. Training is open, as it stays for
/// ever after the first sign-in. A test of the app without a session starts from this; a test of the
/// sign-in page itself starts from [fakeOnline] with an empty vault.
Future<Online> signedInOnce(FakeService service, {FakeGoogle? google}) async {
  final online = fakeOnline(service, vault: FakeVault()..text = jsonEncode({'in': true}), google: google);
  await online.load();
  return online;
}
