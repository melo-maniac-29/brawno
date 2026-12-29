/// The real service on this computer, for the stories.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

class Server {
  Server._(this._process, this._lines, this.url, this.data);
  final Process _process;
  final StreamIterator<String> _lines;
  final Uri url;
  final String data;

  static Future<Server> start() async {
    final process = await Process.start('node', ['service/test/serve.mjs']);
    unawaited(stderr.addStream(process.stderr));
    final lines = StreamIterator(process.stdout.transform(utf8.decoder).transform(const LineSplitter()));
    while (await lines.moveNext()) {
      if (!lines.current.startsWith('{')) continue;
      final ready = jsonDecode(lines.current) as Map<String, dynamic>;
      return Server._(process, lines, Uri.parse(ready['url'] as String), ready['data'] as String);
    }
    throw StateError('The service did not start');
  }

  Future<String> token(String sub, String nonce) async {
    _process.stdin.writeln('token $sub $nonce');
    await _lines.moveNext();
    return _lines.current;
  }

  /// What the maintainer does, with the maintainer's own command.
  Future<void> approve(String plan, int version) async {
    final done = await Process.run('node', ['service/review', '--persist-to', data, 'approve', plan, '$version']);
    expect(done.exitCode, 0, reason: '${done.stdout}${done.stderr}');
  }

  Future<void> stop() async {
    await _process.stdin.close();
    await _process.exitCode.timeout(const Duration(seconds: 20), onTimeout: () => _process.kill() ? -1 : -1);
  }
}
