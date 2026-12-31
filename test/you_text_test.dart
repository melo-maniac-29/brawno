import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/format.dart';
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

  test('past sets: the weight once, then the reps, a new weight on a new line, warm-ups last', () {
    ({String work, String warmUp}) say(
      List<(int?, int?, SetType)> sets, {
      Kind kind = Kind.weightReps,
      bool pounds = false,
    }) => setsText(
      [for (final (grams, reps, type) in sets) (Values(weightGrams: grams, reps: reps), type)],
      kind,
      pounds: pounds,
      miles: false,
    );
    const n = SetType.normal;
    expect(say([(47500, 10, n), (47500, 10, n), (47500, 9, n)]), (work: '47.5 kg: 10, 10, 9', warmUp: ''));
    expect(say([(25000, 10, SetType.warmUp), (30000, 14, n), (30000, 14, n), (27500, 13, SetType.failure)]), (
      work: '30 kg: 14, 14\n27.5 kg: 13, all you can',
      warmUp: 'Warm-up 25 kg: 10',
    ));
    expect(say([(30000, 8, n), (20000, 12, SetType.drop)]).work, '30 kg: 8\n20 kg: 12, lighter set');
    expect(say([(45359, 8, n), (45359, 7, n)], pounds: true).work, '100 lb: 8, 7');
    expect(say([(null, 12, n), (null, 10, n)], kind: Kind.bodyweightReps).work, '12, 10 times');
    expect(say([(null, 1, n)], kind: Kind.bodyweightReps).work, '1 time');
    expect(say([(10000, 8, n)], kind: Kind.bodyweightAdded).work, '+10 kg: 8');
    expect(say([(20000, 8, n)], kind: Kind.bodyweightAssisted).work, '20 kg help: 8');
    expect(say([(10000, 5, SetType.warmUp)]), (work: '', warmUp: 'Warm-up 10 kg: 5'));
    expect(
      setsText(
        [(const Values(durationS: 45), n), (const Values(durationS: 30), SetType.failure)],
        Kind.duration,
        pounds: false,
        miles: false,
      ).work,
      '0:45, 0:30, all you can',
    );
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
    expect(say(Kind.weightReps, const Values(reps: 10)), '10 times');
    expect(say(Kind.bodyweightReps, const Values(reps: 1)), '1 time');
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
