import 'dart:io';

import 'package:fit_app/app.dart';
import 'package:fit_app/main.dart';
import 'package:fit_app/online/newer.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support.dart';

void main() {
  tearDown(() => newer.value = null);

  test('a version is newer by its numbers, not its letters, and nonsense never is', () {
    expect(isNewer('1.10.0', '1.9.3'), isTrue);
    expect(isNewer('2.0.0', '1.9.9'), isTrue);
    for (final not in ['1.1.0', '1.0.9', '', '2', '2.0', 'v2.0.0', '2.0.0-rc', '99999.0.0']) {
      expect(isNewer(not, '1.1.0'), isFalse, reason: not);
    }
  });

  group('asking', () {
    late HttpServer server;
    var answer = '';
    setUp(() async {
      HttpOverrides.global = null;
      server = await HttpServer.bind('127.0.0.1', 0);
      server.listen((r) {
        expect(r.uri.path, '/app.json');
        r.response
          ..write(answer)
          ..close();
      });
    });
    tearDown(() => server.close(force: true));
    Future<String?> said(String text) async {
      answer = text;
      await lookForNewer(from: 'http://127.0.0.1:${server.port}', mine: '1.1.0');
      return newer.value;
    }

    test('says a newer one, and takes it back once it is the same', () async {
      expect(await said('{"version":"1.2.0"}'), '1.2.0');
      expect(await said('{"version":"1.1.0"}'), isNull);
    });

    test('says nothing for a broken answer or none', () async {
      expect(await said('<html>'), isNull);
      expect(await said('{"version":3}'), isNull);
      final port = server.port;
      await server.close(force: true);
      await lookForNewer(from: 'http://127.0.0.1:$port', mine: '1.1.0');
      expect(newer.value, isNull);
    });
  });

  group('on the screen', () {
    useRealStore();
    setUp(() => settings.value = settings.value.change(welcomed: true));

    testWidgets('a dot leads to You, which says it; with none there is neither', (tester) async {
      await tester.pumpWidget(const FitApp());
      expect(find.bySemanticsLabel('You, something waits'), findsNothing);
      newer.value = '1.2.0';
      await tester.pump();
      expect(find.bySemanticsLabel('You, something waits'), findsOneWidget);
      await tester.tap(find.descendant(of: find.byType(TabNav), matching: find.text('You')));
      await tester.answer();
      expect(find.text('Brawno 1.2.0 is ready'), findsOneWidget);
    });
  });
}
