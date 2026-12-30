/// What a team workout needs of the phone: a web socket, and a small file to remember it in.
library;

import 'dart:async';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// An open web socket.
abstract interface class Line {
  /// Ends when the socket closes, from either side.
  Stream<String> get messages;
  void send(String text);
  void close();

  /// Why it closed, once it has.
  int? get closeCode;
}

/// Opens one, or throws.
typedef Dial = Future<Line> Function(Uri url, Map<String, String> headers);

Future<Line> dialSocket(Uri url, Map<String, String> headers, {Duration patience = const Duration(seconds: 15)}) async {
  final client = HttpClient();
  final opening = WebSocket.connect('$url', headers: headers, customClient: client);
  try {
    return _Socket(await opening.timeout(patience));
  } on TimeoutException {
    // Not left to open later: the service would take it for another phone of the account.
    client.close(force: true);
    unawaited(opening.then<void>((late) => late.close(), onError: (Object _) {}));
    rethrow;
  }
}

class _Socket implements Line {
  _Socket(this._socket);
  final WebSocket _socket;

  @override
  Stream<String> get messages => _socket.where((m) => m is String).cast<String>();

  @override
  void send(String text) => _socket.add(text);

  @override
  void close() => _socket.close(WebSocketStatus.normalClosure);

  @override
  int? get closeCode => _socket.closeCode;
}

/// What is remembered about team workouts: which one the running workout is in, and two switches.
abstract interface class Memo {
  Future<String?> read();
  Future<void> write(String text);
}

class PhoneMemo implements Memo {
  PhoneMemo({this.folder = getApplicationSupportDirectory});
  final Future<Directory> Function() folder;
  Future<void> _last = Future.value();

  Future<File> _file() async => File('${(await folder()).path}/team.json');

  @override
  Future<String?> read() async {
    final file = await _file();
    return await file.exists() ? file.readAsString() : null;
  }

  /// One write at a time, and each put in place whole: never half a file.
  @override
  Future<void> write(String text) {
    final writing = _last.then((_) async {
      final file = await _file();
      final next = await File('${file.path}.new').writeAsString(text, flush: true);
      await next.rename(file.path);
    });
    _last = writing.then<void>((_) {}, onError: (Object _) {});
    return writing;
  }
}
