import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fit_app/online/api.dart';
import 'package:fit_app/ui/format.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers every request with [status] and [body], and remembers what was asked.
class _Server {
  _Server(this.status, this.body);
  final int status;
  final Object? body;
  final asked = <({String method, Uri url, Map<String, String> headers, String? body})>[];

  Future<Answer> call(String method, Uri url, Map<String, String> headers, String? sent) async {
    asked.add((method: method, url: url, headers: headers, body: sent));
    return (status: status, body: body == null ? '' : jsonEncode(body));
  }
}

Api _api(Send send, {String base = 'https://service.test', String? token}) =>
    Api(Uri.parse(base), send: send, token: () => token);

Future<Problem> _problem(Future<Object?> call) async {
  try {
    await call;
  } on Problem catch (p) {
    return p;
  }
  fail('no problem');
}

void main() {
  test('only https, or this computer while developing', () {
    Uri? allowed(String url, {bool debug = false}) => serviceAddress(url, debug: debug);
    expect(allowed('https://api.example.org'), Uri.parse('https://api.example.org'));
    for (final local in ['http://localhost:8787', 'http://127.0.0.1:8787', 'http://10.0.2.2:8787']) {
      expect(allowed(local, debug: true), Uri.parse(local));
      expect(allowed(local), isNull);
    }
    for (final bad in ['http://api.example.org', 'ftp://x', '', 'api.example.org', 'http://10.0.2.20', 'https://']) {
      expect(allowed(bad, debug: true), isNull, reason: bad);
    }
  });

  test('a signed-in write carries the token and its id, and a read carries neither body nor id', () async {
    final server = _Server(200, {'items': <Object>[], 'next': null});
    final api = _api(server.call, token: 'secret');
    await api.write('PUT', '/v1/follows/abc', writeId: 'w' * 32);
    await api.plans(search: 'legs & back', days: 3, cursor: 'c1');
    final [write, read] = server.asked;
    expect(write.headers['Authorization'], 'Bearer secret');
    expect(write.headers['Write-Id'], 'w' * 32);
    expect(read.url.toString(), 'https://service.test/v1/plans?days=3&q=legs+%26+back&cursor=c1');
    expect(read.body, isNull);
    expect(read.headers.containsKey('Write-Id'), isFalse);
  });

  test('what stands after a ? in a path is sent as the query, not as part of the path', () async {
    final server = _Server(204, null);
    await _api(server.call, token: 'secret').request('DELETE', '/v1/meets/abc?start=5', writeId: 'w' * 32);
    expect(server.asked.single.url.toString(), 'https://service.test/v1/meets/abc?start=5');
  });

  test('every error code is said in a plain sentence', () async {
    const codes = [
      'bad_request',
      'bad_plan',
      'too_large',
      'bad_token',
      'signed_out',
      'birth_date_needed',
      'too_young',
      'barred',
      'adults_only',
      'forbidden',
      'not_found',
      'handle_taken',
      'name_needed',
      'write_id_needed',
      'write_id_reused',
      'too_many',
      'rate_limited',
      'daily_limit',
      'internal',
      'something_new',
    ];
    final said = <String>{};
    for (final code in codes) {
      final server = _Server(400, {
        'error': {'code': code, 'message': 'The service says so'},
      });
      final problem = await _problem(_api(server.call).me());
      expect(problem.code, code);
      expect(problem.sentence, endsWith('.'), reason: code);
      expect(problem.sentence, isNot(contains('_')), reason: code);
      expect(errorText(problem), problem.sentence);
      said.add(problem.sentence);
    }
    // Where the service explains which field is wrong, its words are shown.
    expect(said, contains('The service says so.'));
    expect(said.length, greaterThan(14));
  });

  test('a used-up day says when the next one starts', () {
    final now = DateTime(2026, 12, 29, 20);
    String at(DateTime time) => Problem('daily_limit', retryAt: time).say(now);
    expect(at(DateTime(2026, 12, 29, 23, 5)), "You have reached today's limit. Try again after 23:05.");
    expect(at(DateTime(2026, 12, 30, 5, 30)), "You have reached today's limit. Try again after 05:30 tomorrow.");
  });

  test('no internet, a slow answer and nonsense are told apart and wait to be tried again', () async {
    final offline = await _problem(_api((_, _, _, _) => throw const SocketException('no route')).me());
    expect((offline.code, offline.waits), ('offline', true));
    expect(offline.sentence, contains('internet'));
    final slow = await _problem(
      Api(
        Uri.parse('https://service.test'),
        token: () => null,
        send: (_, _, _, _) => Completer<Answer>().future,
        timeout: const Duration(milliseconds: 10),
      ).me(),
    );
    expect((slow.code, slow.waits), ('timeout', true));
    for (final body in ['<html>', '{"error":{}}', '']) {
      final odd = await _problem(_api((_, _, _, _) async => (status: 502, body: body)).me());
      expect((odd.code, odd.waits), ('bad_answer', true), reason: body);
    }
    expect(Problem('not_found').waits, isFalse);
    expect(Problem('daily_limit').waits, isTrue);
  });

  test('a service that is turned away by Cloudflare is left alone until it can answer', () async {
    Future<Problem> from(String page) => _problem(_api((_, _, _, _) async => (status: 429, body: page)).me());
    // The free plan's requests for the day are used up: they start again at midnight UTC.
    final full = await from('<html>error code: 1027</html>');
    expect((full.code, full.waits), ('daily_limit', true));
    final now = DateTime.now().toUtc();
    expect(full.retryAt!.toUtc(), DateTime.utc(now.year, now.month, now.day + 1));
    final busy = await from('<html>slow down</html>');
    expect((busy.code, busy.waits), ('rate_limited', true));
  });

  test('an entry that cannot be read is left out, not the whole page', () async {
    final server = _Server(200, {
      'items': [
        {'id': 'a', 'handle': 'asha', 'name': 'Asha'},
        {'id': 'b', 'name': 7},
        'nonsense',
      ],
      'next': 'c2',
    });
    final page = await _api(server.call).following();
    expect(page.items.map((p) => p.id), ['a']);
    expect(page.next, 'c2');
  });

  /// A real server on this computer, for what only the real transport does.
  Future<Api> served(void Function(HttpRequest) answer) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen(answer);
    return Api(Uri.parse('http://127.0.0.1:${server.port}'), token: () => 'secret');
  }

  test('a redirect is not followed, so the token goes nowhere else', () async {
    final asked = <String>[];
    final api = await served((request) async {
      asked.add(request.uri.path);
      request.response.statusCode = 302;
      request.response.headers.set('location', '/elsewhere');
      await request.response.close();
    });
    expect((await _problem(api.me())).code, 'bad_answer');
    expect(asked, ['/v1/me']);
  });

  test('an answer larger than any of the service is given up', () async {
    final api = await served((request) async {
      // Valid, and far too long.
      request.response.write('{"nonce":"n"${' ' * (5 * 1024 * 1024)}}');
      await request.response.close().catchError((_) {});
    });
    expect((await _problem(api.nonce())).code, 'offline');
  });
}
