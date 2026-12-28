import 'package:fit_app/library/wording.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('time is typed as seconds or minutes and seconds', () {
    expect(parseDuration('45'), 45);
    expect(parseDuration('1:30'), 90);
    expect(parseDuration('90:00'), 5400);
    for (final bad in ['', '.', '-5', '1:75', '1:2:3', '999999']) {
      expect(parseDuration(bad), isNull, reason: bad);
    }
  });

  test('distance is stored in metres', () {
    expect(parseDistance('2,5', miles: false), 2500);
    expect(parseDistance('1', miles: true), 1609);
    expect(formatDistance(1609, miles: true), '1');
    for (final bad in ['', '.', '-1', '100000']) {
      expect(parseDistance(bad, miles: false), isNull, reason: bad);
    }
  });

  test('reps are whole numbers', () {
    expect(parseReps('12'), 12);
    for (final bad in ['', '1,5', '-1', '1000000']) {
      expect(parseReps(bad), isNull, reason: bad);
    }
  });

  test('days are named as people say them', () {
    final now = DateTime(2026, 12, 29, 1);
    String day(DateTime when) => dayText(when.millisecondsSinceEpoch, now);
    expect(day(DateTime(2026, 12, 29, 0, 30)), 'today');
    expect(day(DateTime(2026, 12, 28, 23, 50)), 'yesterday');
    expect(day(DateTime(2026, 12, 26)), 'Saturday');
    expect(day(DateTime(2026, 12, 21)), '21 December');
    expect(day(DateTime(2025, 12, 29)), '29 December 2025');
  });
}
