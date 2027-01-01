import 'package:fit_app/library/wording.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/format.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('time is typed as seconds or minutes and seconds', () {
    expect(parseTime('45'), 45);
    expect(parseTime('1:30'), 90);
    expect(parseTime('90:00'), 5400);
    for (final bad in ['', '.', '-5', '1:75', '1:2:3', '999999']) {
      expect(parseTime(bad), isNull, reason: bad);
    }
  });

  test('in a sentence a name starts small, unless it is a name or letters', () {
    expect(midway('Leg press'), 'leg press');
    expect(midway('EZ bar curl'), 'EZ bar curl');
    expect(midway('Romanian deadlift'), 'Romanian deadlift');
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
    String day(DateTime when) => relativeDay(dayOf(when.millisecondsSinceEpoch), now, inText: true);
    expect(day(DateTime(2026, 12, 29, 0, 30)), 'today');
    expect(day(DateTime(2026, 12, 28, 23, 50)), 'yesterday');
    expect(day(DateTime(2026, 12, 26)), 'Saturday');
    expect(day(DateTime(2026, 12, 21)), '21 December');
    expect(day(DateTime(2025, 12, 29)), '29 December 2025');
  });

  test('a session is as long as its set-ups, sets and rests', () {
    Exercise of(String id, List<String> equipment) => Exercise(
      id: id,
      name: id,
      equipment: equipment,
      kind: Kind.weightReps,
      muscles: const [],
      mistakes: const [],
      custom: false,
    );
    PlannedSet set({int? reps, int? max, int? seconds, int rest = 0}) => PlannedSet(
      setType: SetType.normal,
      target: Values(reps: reps, durationS: seconds),
      repsMax: max,
      restS: rest,
    );
    int minutes(List<(Exercise, List<PlannedSet>)> work) => routineMinutes(
      Routine(
        id: 0,
        name: 'R',
        exercises: [
          for (final (e, sets) in work)
            RoutineExercise(section: Section.workout, exerciseId: e.id, notes: '', sets: sets, alternatives: const []),
        ],
      ),
      {for (final (e, _) in work) e.id: e},
    );
    final work = [
      // 150 s to set up, 3 x (8 times at 3 s + 120 s): 582 s.
      (of('barbell-bench-press', ['Barbell', 'Bench']), List.filled(3, set(reps: 6, max: 10, rest: 120))),
      // 30 s, 2 x (30 s + 60 s): 210 s.
      (of('push-up', ['No equipment']), List.filled(2, set(reps: 10, rest: 60))),
      // 60 s, 2 x (36 s for each arm + 60 s): 324 s.
      (of('dumbbell-single-arm-row', ['Dumbbells', 'Bench']), List.filled(2, set(reps: 12, rest: 60))),
      // 30 s, 2 x (45 s held + 30 s): 180 s.
      (of('front-plank-on-elbows', ['No equipment']), List.filled(2, set(seconds: 45, rest: 30))),
      // 120 s, 30 s of reps + 90 s: 240 s.
      (of('cable-pec-fly', ['Cable']), [set(reps: 8, max: 12, rest: 90)]),
    ];
    // 1536 s is 25.6 min, to the nearest 5.
    expect(minutes(work), 25);
    // Set-up alone, ten of each: 5, 10, 20 and 25 min.
    for (final (equipment, expected) in [('No equipment', 5), ('Kettlebell', 10), ('Machine', 20), ('Barbell', 25)]) {
      expect(
        minutes([
          for (var i = 0; i < 10; i++) (of('$i', [equipment]), <PlannedSet>[]),
        ]),
        expected,
        reason: equipment,
      );
    }
  });
}
