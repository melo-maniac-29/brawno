/// Stand-ins for the web socket and the file on the phone, for tests only.
library;

import 'dart:async';
import 'dart:convert';

import 'package:fit_app/team/line.dart';

class FakeLine implements Line {
  FakeLine(this.url, this.headers);
  final Uri url;
  final Map<String, String> headers;
  final _messages = StreamController<String>();
  final sent = <String>[];
  var closed = false;

  /// The service answers a ping by itself; false for a connection that has died without saying so.
  var answers = true;

  @override
  int? closeCode;

  @override
  Stream<String> get messages => _messages.stream;

  @override
  void send(String text) {
    if (closed) return;
    sent.add(text);
    if (text == 'ping' && answers) _messages.add('pong');
  }

  @override
  void close() {
    closed = true;
    if (!_messages.isClosed) _messages.close();
  }

  /// The service closes it.
  void drop([int? code]) {
    closeCode = code;
    close();
  }

  void hear(Map<String, Object?> message) => _messages.add(jsonEncode(message));

  Iterable<Map<String, dynamic>> get said => [
    for (final text in sent)
      if (text != 'ping') jsonDecode(text) as Map<String, dynamic>,
  ];

  List<Map<String, dynamic>> get updates => [
    for (final m in said)
      if (m['type'] == 'update') m,
  ];
}

class FakeSocket {
  final lines = <FakeLine>[];
  var tries = 0;

  /// Refuse to open, as without internet.
  var down = false;

  Future<Line> dial(Uri url, Map<String, String> headers) async {
    tries++;
    if (down) throw const FormatException('down');
    final line = FakeLine(url, headers);
    lines.add(line);
    return line;
  }

  FakeLine get line => lines.last;
}

class FakeMemo implements Memo {
  String? text;

  @override
  Future<String?> read() async => text;

  @override
  Future<void> write(String value) async => text = value;
}
