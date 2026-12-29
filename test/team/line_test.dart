/// The phone's own socket and file, against a real server and a real folder.
library;

import 'dart:async';
import 'dart:io';

import 'package:fit_app/team/line.dart';
import 'package:flutter_test/flutter_test.dart';

import '../timers.dart';

void main() {
  test('a socket that does not open in time is never left to open later', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final (arrived, givenUp, ended) = (Completer<void>(), Completer<void>(), Completer<String>());
    server.listen((request) async {
      arrived.complete();
      await givenUp.future;
      try {
        final socket = await WebSocketTransformer.upgrade(request);
        socket.listen((_) {}, onDone: () => ended.complete('closed'), onError: (Object _) {});
      } on Object {
        ended.complete('never opened');
      }
    });
    const patience = Duration(hours: 1);
    final timers = HeldTimers(from: patience);
    final refused = expectLater(
      timers.run(() => dialSocket(Uri.parse('ws://127.0.0.1:${server.port}/'), {}, patience: patience)),
      throwsA(isA<TimeoutException>()),
    );
    // The patience ends while the service has the request and has not answered it.
    await arrived.future;
    timers.single.ring();
    await refused;
    givenUp.complete();
    expect(await ended.future, isNotEmpty);
  });

  group('what is remembered', () {
    late Directory folder;
    late PhoneMemo memo;
    setUp(() async {
      folder = await Directory.systemTemp.createTemp('memo');
      memo = PhoneMemo(folder: () async => folder);
      addTearDown(() => folder.delete(recursive: true));
    });

    test('is put in place whole, never written over', () async {
      await memo.write('the first, which is rather long');
      final old = File('${folder.path}/team.json').openSync();
      addTearDown(old.closeSync);
      await memo.write('second');
      expect(String.fromCharCodes(old.readSync(100)), 'the first, which is rather long');
      expect(await memo.read(), 'second');
      expect(folder.listSync(), hasLength(1));
    });

    test('is the last of many written at once', () async {
      await Future.wait([for (var i = 0; i < 30; i++) memo.write('$i ' * (30 - i))]);
      expect(await memo.read(), '29 ');
      expect(folder.listSync(), hasLength(1));
    });
  });
}
