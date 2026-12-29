/// What a team workout needs of the phone: a web socket, and a small file to remember it in.
library;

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

Future<Line> dialSocket(Uri url, Map<String, String> headers) async =>
    _Socket(await WebSocket.connect('$url', headers: headers).timeout(const Duration(seconds: 15)));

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
  Future<File> _file() async => File('${(await getApplicationSupportDirectory()).path}/team.json');

  @override
  Future<String?> read() async {
    final file = await _file();
    return await file.exists() ? file.readAsString() : null;
  }

  @override
  Future<void> write(String text) async => (await _file()).writeAsString(text, flush: true);
}
