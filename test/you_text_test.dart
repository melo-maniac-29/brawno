import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:fit_app/you/dates.dart';
import 'package:fit_app/you/values.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('days are named by how long ago they were', () {
    final now = DateTime(2026, 12, 29, 9); // Tuesday
    expect(relativeDay(DateTime(2026, 12, 29, 0, 5), now), 'Today');
    expect(relativeDay(DateTime(2026, 12, 28, 23, 50), now), 'Yesterday');
    expect(relativeDay(DateTime(2026, 12, 26), now), 'Saturday');
    expect(relativeDay(DateTime(2026, 12, 23), now), 'Wednesday');
    expect(relativeDay(DateTime(2026, 12, 22), now), 'Tuesday 22 December');
    expect(relativeDay(DateTime(2025, 12, 31), now), 'Wednesday 31 December 2025');
  });

  test('the month grid starts on Monday and covers whole weeks', () {
    // December 2026 starts on a Tuesday, February 2027 on a Monday, November 2026 on a Sunday.
    expect(leadingBlanks(DateTime(2026, 12)), 1);
    expect(leadingBlanks(DateTime(2027, 2)), 0);
    expect(leadingBlanks(DateTime(2026, 11)), 6);
    expect(weekStart(DateTime(2026, 12, 1)), DateTime(2026, 11, 30));
    expect(weekStart(DateTime(2026, 11, 30, 23, 59)), DateTime(2026, 11, 30));
    expect(daysIn(DateTime(2028, 2)), 29);
  });

  test('the sentence about this month', () {
    final now = DateTime(2026, 12, 16); // Wednesday of the third week
    String say(List<int> days) => monthSentence(DateTime(2026, 12), [for (final d in days) DateTime(2026, 12, d)], now);
    expect(say([]), 'No workouts yet this month.');
    expect(say([15]), '1 workout so far.');
    expect(say([1, 8, 15]), "3 workouts so far. You haven't missed a week.");
    expect(say([1, 8]), "2 workouts so far. You haven't missed a week.", reason: 'this week is not over');
    expect(say([1, 15]), '2 workouts so far.');
  });

  test('the sentence about a past month', () {
    final now = DateTime(2026, 12, 16);
    String say(List<DateTime> days) => monthSentence(DateTime(2026, 11), days, now);
    expect(say([]), 'No workouts in November.');
    // November 2026 touches six weeks; the first has only Sunday the 1st in November.
    expect(
      say([
        for (final d in [2, 9, 16, 23, 30]) DateTime(2026, 11, d),
      ]),
      '5 workouts in November.',
    );
    final every = [
      DateTime(2026, 10, 31),
      for (final d in [2, 9, 16, 23, 30]) DateTime(2026, 11, d),
    ];
    expect(say(every), "5 workouts in November. You didn't miss a week.");
  });

  test('time taken', () {
    expect(minutesText(const Duration(seconds: 20)), '1 min');
    expect(minutesText(const Duration(minutes: 48, seconds: 10)), '48 min');
    expect(minutesText(const Duration(minutes: 65)), '1 h 5 min');
    expect(minutesText(const Duration(hours: 2)), '2 h');
  });

  test('a set reads according to its kind', () {
    String say(Kind kind, Values v, {bool pounds = false, bool miles = false}) =>
        setText(kind, v, pounds: pounds, miles: miles);
    const heavy = Values(weightGrams: 22500, reps: 10);
    expect(say(Kind.weightReps, heavy), '22.5 kg × 10');
    expect(say(Kind.weightReps, heavy, pounds: true), '49.6 lb × 10');
    expect(say(Kind.weightReps, const Values(reps: 10)), '10 reps');
    expect(say(Kind.bodyweightReps, const Values(reps: 1)), '1 rep');
    expect(say(Kind.bodyweightAdded, heavy), '+22.5 kg × 10');
    expect(say(Kind.bodyweightAssisted, heavy), '−22.5 kg × 10');
    expect(say(Kind.duration, const Values(durationS: 90)), '1:30');
    const run = Values(distanceM: 5000, durationS: 1500);
    expect(say(Kind.distanceDuration, run), '5 km in 25:00');
    expect(say(Kind.distanceDuration, run, miles: true), '3.11 mi in 25:00');
    expect(say(Kind.distanceDuration, const Values(durationS: 60)), '1:00');
  });

  test('typed times and distances, and what is refused', () {
    expect(parseTime('90'), 90);
    expect(parseTime('1:30'), 90);
    expect(parseTime('1:02:05'), 3725);
    for (final bad in ['', ':', '1:60', '-5', '1,5', '999999']) {
      expect(parseTime(bad), isNull, reason: bad);
    }
    expect(parseDistance('2,5', miles: false), 2500);
    expect(parseDistance('1', miles: true), 1609);
    for (final bad in ['', '.', '-1', '1001']) {
      expect(parseDistance(bad, miles: false), isNull, reason: bad);
    }
    expect(parseReps('12'), 12);
    for (final bad in ['', '1.5', '-1', '10001']) {
      expect(parseReps(bad), isNull, reason: bad);
    }
  });
}
