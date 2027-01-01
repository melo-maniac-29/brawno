/// What a picture is of, read from the training on the phone.
library;

import 'dart:math';

import 'package:fit_app/app.dart';
import 'package:fit_app/progress/records.dart';
import 'package:fit_app/progress/series.dart';
import 'package:fit_app/progress/year.dart';
import 'package:fit_app/share/card.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/painted_body.dart';

/// All workouts from [from] to the end of today. Newest first.
Future<List<WorkoutSummary>> allWorkouts(DateTime now, {DateTime? from}) => store.workoutsBetween(
  fromMs: from?.millisecondsSinceEpoch ?? 0,
  toMs: DateTime(now.year, now.month, now.day + 1).millisecondsSinceEpoch,
);

/// Those that count, as for weeks in a row.
Future<List<WorkoutSummary>> countedWorkouts(DateTime now, {DateTime? from}) async => [
  for (final w in await allWorkouts(now, from: from))
    if (w.counts) w,
];

Future<List<DateTime>> trainedDays(DateTime now) async => [
  for (final w in await countedWorkouts(now)) dayOf(w.startedMs),
];

/// The muscles worked from [fromMs] up to [toMs], and how red each is.
Future<Map<String, double>> redBetween(int fromMs, int toMs) async =>
    redness({for (final m in await store.muscleSets(fromMs: fromMs, toMs: toMs)) m.muscle: m.sets});

Future<SharedWorkout> sharedWorkout(int id) async {
  final workout = await store.workout(id: id);
  final work = [
    for (final row in workout.exercises)
      if (row.section == Section.workout) row,
  ];
  final done = {
    for (final row in work)
      row.id: [
        for (final set in row.sets)
          if (set.doneAtMs != null && set.setType != SetType.warmUp) set,
      ],
  };
  return SharedWorkout(
    name: workout.name,
    day: dayOf(workout.startedMs),
    length: timeBetween(workout.startedMs, workout.endedMs ?? workout.startedMs),
    sets: done.values.fold(0, (sum, sets) => sum + sets.length),
    rows: [
      for (final row in work)
        if (done[row.id]!.isNotEmpty) _row(row.exercise, done[row.id]!),
    ],
    best: await _best(workout),
    red: await redBetween(workout.startedMs, workout.startedMs + 1),
    female: settings.value.femaleBody,
  );
}

int? _most(Iterable<int?> values) => values.nonNulls.fold<int?>(null, (a, b) => a == null ? b : max(a, b));

CardRow _row(Exercise e, List<WorkoutSet> sets) {
  final units = settings.value;
  final grams = fieldsFor(e).contains(Field.weight) ? _most(sets.map((s) => s.values.weightGrams)) : null;
  if (grams != null && grams > 0) {
    final sign = e.kind == Kind.bodyweightAdded
        ? '+'
        : e.kind == Kind.bodyweightAssisted
        ? '−'
        : '';
    // With help, less is the heavier work.
    final of = e.kind == Kind.bodyweightAssisted ? sets.map((s) => s.values.weightGrams).nonNulls.reduce(min) : grams;
    return (
      exercise: e.name,
      weight: '$sign${formatWeight(of, pounds: units.pounds)} ${weightUnit(pounds: units.pounds)}',
      other: null,
    );
  }
  final reps = _most(sets.map((s) => s.values.reps));
  final seconds = _most(sets.map((s) => s.values.durationS));
  final metres = _most(sets.map((s) => s.values.distanceM));
  return (
    exercise: e.name,
    weight: null,
    other: reps != null
        ? times(reps)
        : metres != null
        ? '${formatDistance(metres, miles: units.miles)} ${distanceUnit(miles: units.miles)}'
        : seconds != null
        ? formatSeconds(seconds)
        : null,
  );
}

/// The new best of this workout to show, a heavier weight before anything else.
Future<Best?> _best(Workout workout) async {
  final found = newRecords(workout);
  if (found.isEmpty) return null;
  final one = found.where((f) => f.set.records.first == RecordKind.heaviestWeight).firstOrNull ?? found.first;
  final (:exercise, :set, record: _) = one;
  final kind = set.records.first;
  final v = set.values;
  final units = settings.value;
  final before = [
    for (final p in await store.exerciseProgress(id: exercise.id, fromMs: 0))
      if (p.startedMs < workout.startedMs) p,
  ];
  String weight(int grams) =>
      '${exercise.kind == Kind.bodyweightAdded ? '+' : ''}${formatWeight(grams, pounds: units.pounds)}';
  String? earlier(int? value, String Function(int) said) => value == null ? null : '${said(value)} before';
  final unit = weightUnit(pounds: units.pounds);
  Best best({String? heavy, String unit = '', int? reps, String? other, String? then}) =>
      (exercise: exercise.name, weight: heavy, unit: unit, reps: reps, other: other, before: then);
  switch (kind) {
    case RecordKind.heaviestWeight:
      var old = _most(before.map((p) => p.weightGrams));
      if (noWeightAdded(exercise.kind, old)) old = null;
      return best(
        heavy: weight(v.weightGrams ?? 0),
        unit: unit,
        reps: v.reps,
        then: earlier(old, (g) => '${weight(g)} $unit'),
      );
    case RecordKind.leastAssistance:
      final old = before.map((p) => p.weightGrams).nonNulls.fold<int?>(null, (a, b) => a == null ? b : min(a, b));
      return best(
        heavy: weight(v.weightGrams ?? 0),
        unit: '$unit help',
        reps: v.reps,
        then: earlier(old, (g) => '${weight(g)} $unit'),
      );
    case RecordKind.oneRepMax || RecordKind.setVolume:
      return best(heavy: weight(v.weightGrams ?? 0), unit: unit, reps: v.reps);
    case RecordKind.mostReps:
      return best(
        other: '${v.reps}',
        unit: v.reps == 1 ? 'time' : 'times',
        then: earlier(_most(before.map((p) => p.reps)), (n) => '$n'),
      );
    case RecordKind.longestDuration:
      return best(
        other: formatSeconds(v.durationS ?? 0),
        then: earlier(_most(before.map((p) => p.durationS)), formatSeconds),
      );
    case RecordKind.longestDistance:
      final short = isLoadedCarry(exercise);
      String far(int m) => formatDistance(m, miles: units.miles, short: short);
      final of = distanceUnit(miles: units.miles, short: short);
      return best(
        other: far(v.distanceM ?? 0),
        unit: of,
        then: earlier(_most(before.map((p) => p.distanceM)), (m) => '${far(m)} $of'),
      );
  }
}

/// The week of [day]: what was done on which of its days.
Future<SharedWeek> sharedWeek(DateTime day) async {
  final from = weekStart(day);
  final to = DateTime(from.year, from.month, from.day + 6);
  final days = <DateTime, List<String>>{};
  // Oldest first.
  for (final w in (await countedWorkouts(to, from: from)).reversed) {
    days.putIfAbsent(dayOf(w.startedMs), () => []).add(w.name);
  }
  return SharedWeek(
    [
      for (final MapEntry(key: date, value: names) in days.entries)
        (day: weekdayNames[date.weekday - 1].substring(0, 3), name: names.join(', ')),
    ],
    from: from,
    to: to,
  );
}

/// The lift that grew most in a calendar year, in grams, with the month it was first done in that year.
typedef Grown = ({Exercise exercise, int then, int now, int thenMs, List<Point> points});

Future<Grown?> strongestOf(int year) async => (await grownOf(year)).firstOrNull;

/// The lifts that grew in a calendar year, the one that grew most first.
Future<List<Grown>> grownOf(int year) async {
  final from = DateTime(year).millisecondsSinceEpoch, to = DateTime(year + 1).millisecondsSinceEpoch;
  final found = <Grown>[];
  for (final done in await store.mostDone(fromMs: from, limit: 8)) {
    final e = done.exercise;
    if (e.kind != Kind.weightReps && e.kind != Kind.bodyweightAdded) continue;
    final points = [
      for (final p in await store.exerciseProgress(id: e.id, fromMs: from))
        if (p.startedMs < to && p.weightGrams != null) p,
    ];
    if (points.length < 2) continue;
    final then = points.first.weightGrams!, now = points.last.weightGrams!;
    if (now > then) {
      found.add((
        exercise: e,
        then: then,
        now: now,
        thenMs: points.first.startedMs,
        points: series(points, Measure.weight),
      ));
    }
  }
  return found..sort((a, b) => (b.now - b.then) - (a.now - a.then));
}

/// Added weight is said with its plus.
String _weight(Exercise e, int grams) =>
    '${e.kind == Kind.bodyweightAdded ? '+' : ''}${formatWeight(grams, pounds: settings.value.pounds)}';

/// "Barbell squat: 30 to 75 kg".
String grownLine(Grown g) => noWeightAdded(g.exercise.kind, g.then)
    ? '${g.exercise.name}: from no added weight to ${_weight(g.exercise, g.now)} '
          '${weightUnit(pounds: settings.value.pounds)}'
    : '${g.exercise.name}: ${_weight(g.exercise, g.then)} to ${_weight(g.exercise, g.now)} '
          '${weightUnit(pounds: settings.value.pounds)}';

SharedLift sharedLift(Grown g) {
  final month = monthName(dayOf(g.thenMs), dayOf(g.thenMs));
  return SharedLift(
    exercise: g.exercise.name,
    now: _weight(g.exercise, g.now),
    unit: weightUnit(pounds: settings.value.pounds),
    then: noWeightAdded(g.exercise.kind, g.then)
        ? 'In $month it was without added weight.'
        : 'In $month it was ${_weight(g.exercise, g.then)}.',
    month: month,
    points: g.points,
    step: groundStep(Measure.weight),
  );
}

/// The year looked back on, as one picture.
SharedYear sharedReview(Review review, DateTime now, {String? lift}) {
  final marks = YearMarksData.year(review.days, review.year, now);
  return SharedYear(
    title: '${review.year}',
    count: review.count,
    weeksWith: review.weeksWith,
    weeks: marks.weeks,
    current: marks.thisWeek,
    lift: lift,
  );
}

/// The last 52 weeks, or fewer with less of a past.
Future<SharedYear> sharedLastWeeks(DateTime now) async {
  final marks = YearMarksData.from(await trainedDays(now), now)!;
  return SharedYear(
    title: marks.current >= 51 ? 'The last 52 weeks' : 'Since ${monthName(marks.start, now)}',
    count: marks.count,
    weeksWith: marks.weeks.where((n) => n > 0).length,
    weeks: marks.weeks,
    current: marks.current,
  );
}
