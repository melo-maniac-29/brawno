import 'package:fit_app/progress/year.dart';
import 'package:flutter_test/flutter_test.dart';

/// Wednesday.
final now = DateTime(2026, 12, 30, 19);
DateTime ago(int weeks, [int day = 0]) => DateTime(2026, 12, 28 - 7 * weeks + day);

void main() {
  test('no workout: nothing to show', () {
    expect(YearMarksData.from([], now), isNull);
  });

  test('one workout this week: twelve columns, the first one marked', () {
    final year = YearMarksData.from([ago(0)], now)!;
    expect(year.weeks, [1, ...List.filled(11, 0)]);
    expect(year.current, 0);
    expect(year.count, 1);
    expect(year.since(now), 'this week. The first of many.');
    expect(year.spoken, '1 workout in 1 week. At most 1 in one week.');
  });

  test('the fewest of 12, 26 and 52 weeks that hold all, beginning with the first week', () {
    expect(YearMarksData.from([ago(1)], now)!.since(now), 'since last week');
    expect(YearMarksData.from([ago(11)], now)!.weeks.length, 12);
    expect(YearMarksData.from([ago(12)], now)!.weeks.length, 26);
    expect(YearMarksData.from([ago(25)], now)!.weeks.length, 26);
    expect(YearMarksData.from([ago(26)], now)!.weeks.length, 52);
    expect(YearMarksData.from([ago(12)], now)!.since(now), 'since October');
    expect(YearMarksData.from([ago(51)], now)!.since(now), 'in the last 52 weeks');
  });

  test('the number is the marks: two on a day, a week over New Year and over a clock change', () {
    final days = [
      // Monday 28 December to Sunday 3 January is one week.
      DateTime(2025, 12, 31), DateTime(2026, 1, 1), DateTime(2026, 1, 1),
      // Weeks around the last Sundays of March and October.
      DateTime(2026, 3, 29), DateTime(2026, 3, 30), DateTime(2026, 10, 25), DateTime(2026, 10, 26),
    ];
    final year = YearMarksData.from(days, DateTime(2026, 11, 1))!;
    expect(year.count, 7);
    expect(year.weeks.fold(0, (a, b) => a + b), 7);
    expect(year.weeks.first, 3);
    expect(year.weeks.where((w) => w == 1).length, 4);
    expect(year.max, 3);
  });

  test('older than 52 weeks is left out, and weeks without one are counted', () {
    final year = YearMarksData.from([ago(60), ago(3), ago(1), ago(1, 2)], now)!;
    expect(year.count, 3);
    // The week still running is not yet one without a workout.
    expect(year.without, 49);
    expect(year.spoken, '3 workouts in 52 weeks. At most 2 in one week. 49 weeks without one.');
  });

  test('a day after this week, as after a clock put back, is not counted', () {
    expect(YearMarksData.from([ago(0), ago(-2)], now)!.count, 1);
    expect(YearMarksData.from([ago(-2)], now), isNull);
  });

  test('400 workouts in two years', () {
    final days = [for (var i = 0; i < 400; i++) DateTime(2026, 12, 30 - i * 2)];
    final year = YearMarksData.from(days, now)!;
    expect(year.weeks.length, 52);
    expect(year.count, year.weeks.fold(0, (a, b) => a + b));
  });

  test('the months under the marks, and Now', () {
    final year = YearMarksData.from([ago(51)], now)!;
    expect(year.labels().map((l) => l.$2), ['January', 'April', 'July', 'October', 'Now']);
    expect(year.labels(few: true).map((l) => l.$2), ['January', 'Now']);
    expect(YearMarksData.from([ago(3)], now)!.labels(), [(3, 'Now')]);
  });

  test('year by year: each past year with its own weeks', () {
    final years = pastYears([
      DateTime(2024, 12, 31),
      DateTime(2025, 1, 1),
      DateTime(2025, 12, 31),
      DateTime(2026, 1, 1),
    ], now);
    expect(years.map((y) => (y.year, y.count)), [(2025, 2), (2024, 1)]);
    for (final y in years) {
      expect(y.weeks.fold(0, (a, b) => a + b), y.count);
    }
    expect(pastYears([DateTime(2026, 1, 1)], now), isEmpty);
  });

  test('in a year that is over no week is this week', () {
    final days = [DateTime(2026, 3, 2), DateTime(2026, 12, 28)];
    final running = YearMarksData.year(days, 2026, DateTime(2026, 12, 30));
    expect(running.thisWeek, running.current);
    expect(running.labels().last.$2, 'Now');
    final over = YearMarksData.year(days, 2026, DateTime(2027, 1, 3));
    expect(over.thisWeek, -1);
    expect(over.labels().map((l) => l.$2), ['April', 'July', 'October']);
  });

  test('Your 2026 is there from 27 December to 15 January, from four workouts on', () {
    final days = [for (var i = 1; i <= 4; i++) DateTime(2026, i)];
    expect(yearInReview(days, DateTime(2026, 12, 26)), isNull);
    expect(yearInReview(days, DateTime(2026, 12, 27))?.year, 2026);
    expect(yearInReview(days, DateTime(2027, 1, 15))?.year, 2026);
    expect(yearInReview(days, DateTime(2027, 1, 16)), isNull);
    expect(yearInReview(days.sublist(1), DateTime(2026, 12, 28)), isNull);
    final review = yearInReview([...days, DateTime(2027, 1, 2)], DateTime(2027, 1, 3))!;
    expect((review.count, review.weeksWith), (4, 4));
  });
}
