// The hill of a lift: what stands in it, and the one sentence that goes with it.
import 'package:fit_app/progress/series.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' as core;
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2027, 1, 20, 9);
  int at(int year, int month, int day) => DateTime(year, month, day, 18).millisecondsSinceEpoch;
  Point p(int month, int day, int value, [int year = 2026]) => (ms: at(year, month, day), value: value);
  test('a light day lies under the hill of its week', () {
    final hill = hillOf([p(10, 5, 40000), p(10, 7, 22500), p(10, 12, 42500), p(10, 19, 45000)], byMonth: false);
    expect(hill, hasLength(1));
    expect([for (final t in hill.single) t.value], [40000, 42500, 45000]);
    expect((hill.single.first.from, hill.single.first.to), (at(2026, 10, 5), at(2026, 10, 7)));
  });

  test('a long range takes the best of each month, over a year\'s turn', () {
    final hill = hillOf([
      p(12, 7, 40000),
      p(12, 21, 45000),
      p(1, 4, 30000, 2027),
      p(1, 11, 35000, 2027),
    ], byMonth: true);
    expect([for (final t in hill.single) t.value], [45000, 35000]);
  });

  test('three weeks without is a break, less is not, also across a clock change', () {
    expect(hillOf([p(3, 1, 1), p(3, 21, 1)], byMonth: false), hasLength(1));
    expect(hillOf([p(3, 1, 1), p(3, 22, 1)], byMonth: false), hasLength(2));
    expect(hillOf([p(10, 20, 1), p(11, 10, 1)], byMonth: true), hasLength(2));
  });

  test('with help the least is the top', () {
    final hill = hillOf([p(10, 5, 30000), p(10, 7, 20000)], byMonth: false, lower: true);
    expect(hill.single.single.value, 20000);
  });

  test('the ground is a little under the lowest, never zero by itself', () {
    expect(groundOf([p(1, 1, 40000), p(1, 8, 60000)], 5000), 35000);
    expect(groundOf([p(1, 1, 40000), p(1, 8, 40000)], 5000), 35000);
    expect(groundOf([p(1, 1, 8), p(1, 8, 12)], 1), 7);
    expect(groundOf([p(1, 1, 0), p(1, 8, 5000)], 5000), 0);
    // Help: the ground is above the most help.
    expect(groundOf([p(1, 1, 20000), p(1, 8, 30000)], 5000, lower: true), 35000);
  });

  core.Exercise exercise([core.Kind kind = core.Kind.weightReps]) => core.Exercise(
    id: 'x',
    name: 'X',
    equipment: const [],
    kind: kind,
    muscles: const [],
    mistakes: const [],
    custom: false,
  );
  core.ProgressPoint point(int ms, {int? grams, int? weightReps, int? reps, int? seconds}) => core.ProgressPoint(
    workoutId: ms,
    startedMs: ms,
    weightGrams: grams,
    weightReps: weightReps,
    reps: reps,
    durationS: seconds,
  );
  core.ProgressPoint lift(int month, int day, int kilos, int times, [int year = 2026]) =>
      point(at(year, month, day), grams: kilos * 1000, weightReps: times, reps: times);
  String? say(List<core.ProgressPoint> points, [Measure measure = Measure.weight, core.Kind? kind]) =>
      thenAndNow(exercise(kind ?? core.Kind.weightReps), measure, points, now)?.said;

  test('nothing is compared from too little', () {
    expect(say([lift(10, 1, 40, 8)]), isNull);
    expect(say([lift(10, 1, 40, 8), lift(12, 1, 50, 8)]), isNull);
    expect(say([lift(1, 1, 40, 8, 2027), lift(1, 5, 45, 8, 2027), lift(1, 14, 50, 8, 2027)]), isNull);
  });

  test('the first two weeks against the last two, and a light day between changes nothing', () {
    expect(
      say([lift(10, 1, 40, 8), lift(10, 8, 35, 8), lift(1, 10, 47, 8, 2027), lift(1, 18, 20, 8, 2027)]),
      '40 kg in October 2026, 47 kg now.',
    );
  });

  test('more times at the same weight, the same, and less', () {
    expect(
      say([lift(10, 1, 40, 8), lift(10, 8, 40, 7), lift(1, 18, 40, 10, 2027)]),
      '40 kg, 8 times in October 2026. 10 times now.',
    );
    final same = [lift(10, 1, 40, 8), lift(11, 8, 45, 8), lift(1, 18, 40, 8, 2027)];
    expect(say(same), '40 kg, 8 times, as in October 2026.');
    expect(say([lift(10, 1, 40, 8), lift(11, 8, 45, 8), lift(1, 18, 30, 8, 2027)]), isNull);
  });

  test('a lift not done lately is not called now', () {
    expect(
      say([lift(9, 1, 40, 8), lift(9, 8, 40, 8), lift(11, 18, 45, 8)]),
      '40 kg in September 2026, 45 kg in November 2026.',
    );
  });

  test('without weights, holds, added weight and help have their own words', () {
    core.ProgressPoint times(int month, int day, int n) => point(at(2026, month, day), reps: n);
    expect(
      say([times(12, 1, 8), times(12, 8, 7), times(12, 28, 12)], Measure.reps, core.Kind.bodyweightReps),
      '8 times on 1 December 2026, 12 times on 28 December 2026.',
    );
    core.ProgressPoint held(int day, int s) => point(at(2027, 1, day), seconds: s);
    expect(
      say([held(1, 40), held(4, 30), held(19, 70)], Measure.time, core.Kind.duration),
      '0:40 on 1 January, 1:10 now.',
    );
    core.ProgressPoint added(int day, int grams) => point(at(2027, 1, day), grams: grams, weightReps: 5, reps: 5);
    expect(
      say([added(1, 5000), added(4, 5000), added(19, 10000)], Measure.weight, core.Kind.bodyweightAdded),
      '+5 kg on 1 January, +10 kg now.',
    );
    expect(
      say([added(1, 30000), added(4, 30000), added(19, 20000)], Measure.weight, core.Kind.bodyweightAssisted),
      '30 kg of help on 1 January, 20 kg now.',
    );
  });
}
