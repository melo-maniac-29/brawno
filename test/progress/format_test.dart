import 'package:fit_app/progress/series.dart' show bound;
import 'package:fit_app/ui/format.dart';
import 'package:flutter/services.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show AnyhowException;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a decimal comma works like a point', () {
    expect(parseWeight('22,5', pounds: false), 22500);
    expect(parseWeight('22.5', pounds: false), 22500);
  });

  test('bad input gives null', () {
    for (final text in ['', '.', ',', '-5', 'abc', '1000.001', '1000000']) {
      expect(parseWeight(text, pounds: false), isNull, reason: '"$text"');
    }
    expect(parseWeight('2205', pounds: true), isNull); // over 1000 kg
    expect(parseWeight('1000', pounds: false), 1000000);
  });

  test('every half pound survives storage as grams', () {
    for (var half = 0; half <= 1000; half++) {
      final shown = half.isEven ? '${half ~/ 2}' : '${half ~/ 2}.5';
      final grams = parseWeight(shown, pounds: true)!;
      expect(formatWeight(grams, pounds: true), shown);
    }
  });

  test('every quarter kilo survives storage as grams', () {
    const quarters = ['', '.25', '.5', '.75'];
    for (var step = 0; step <= 1200; step++) {
      final shown = '${step ~/ 4}${quarters[step % 4]}';
      final grams = parseWeight(shown, pounds: false)!;
      expect(formatWeight(grams, pounds: false), shown);
    }
  });

  test('a weight of the other unit is written short', () {
    expect(formatWeight(77500, pounds: true), '170.9');
    expect(formatWeight(2000, pounds: true), '4.4');
    expect(formatWeight(80300, pounds: true), '177');
    expect(formatWeight(parseWeight('25', pounds: true)!, pounds: false), '11.3');
    expect(formatWeight(parseWeight('135', pounds: true)!, pounds: false), '61.2');
    expect(formatWeight(100000, pounds: false), '100');
  });

  test('what was typed comes back as typed', () {
    for (final text in ['1.25', '2.5', '22.33', '61.13', '1.125', '0.5', '100']) {
      expect(formatWeight(parseWeight(text, pounds: false)!, pounds: false), text);
    }
    for (final text in ['1.25', '2.5', '7.5', '22.33', '0.25', '143.3', '1000']) {
      expect(formatWeight(parseWeight(text, pounds: true)!, pounds: true), text);
    }
  });

  test('clock', () {
    expect(formatClock(const Duration(seconds: 90)), '1:30');
    expect(formatClock(const Duration(seconds: 52)), '0:52');
    expect(formatClock(const Duration(hours: 1, minutes: 2, seconds: 5)), '1:02:05');
  });

  test('every kind of error reads as plain words', () {
    expect(errorText(AnyhowException('Give it a name\n\nStack backtrace')), 'Give it a name');
    expect(errorText(StateError('That workout does not exist')), 'That workout does not exist');
    expect(errorText('A workout cannot end before it starts'), 'A workout cannot end before it starts');
    expect(errorText(const FormatException('bad')), 'Something went wrong. Try again.');
    // What a phone says for itself is not for people; what our Android code says is.
    expect(
      errorText(PlatformException(code: 'error', message: 'java.lang.IllegalStateException: at A.b(C.kt:7)')),
      'The phone could not do that. Try again.',
    );
    expect(errorText(MissingPluginException('No implementation found')), 'The phone could not do that. Try again.');
    expect(
      errorText(PlatformException(code: 'phone', message: 'No app on this phone opens links.')),
      'No app on this phone opens links.',
    );
  });

  test('a number never parts from its unit, nor hours from their minutes', () {
    expect(bound('1 h 28 min, 47.5 kg, 10 times'), '1\u00a0h\u00a028\u00a0min, 47.5\u00a0kg, 10\u00a0times');
  });
}
