/// The values of an exercise or of body weight over time, and what they say.
library;

import 'package:fit_app/app.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/format.dart';

/// One measured value at one instant.
typedef Point = ({int ms, int value});

/// What can be drawn of an exercise.
enum Measure { weight, oneRepMax, volume, reps, time, distance }

int? _valueOf(ProgressPoint p, Measure measure) => switch (measure) {
  Measure.weight => p.weightGrams,
  Measure.oneRepMax => p.oneRepMaxGrams,
  Measure.volume => p.volume,
  Measure.reps => p.reps,
  Measure.time => p.durationS,
  Measure.distance => p.distanceM,
};

List<Point> series(List<ProgressPoint> points, Measure measure) => [
  for (final p in points)
    if (_valueOf(p, measure) case final value?) (ms: p.startedMs, value: value),
];

/// Those worth showing for this exercise that have anything to show, the main one first.
List<Measure> measuresFor(Exercise e, List<ProgressPoint> points) => [
  for (final measure in switch (e.kind) {
    Kind.weightReps => const [Measure.weight, Measure.oneRepMax, Measure.volume],
    Kind.bodyweightReps => const [Measure.reps],
    Kind.bodyweightAdded || Kind.bodyweightAssisted => const [Measure.weight, Measure.reps],
    Kind.duration => const [Measure.time],
    Kind.distanceDuration => const [Measure.distance, Measure.time],
  })
    if (points.any(
      (p) => _valueOf(p, measure) != null && !(measure == Measure.weight && noWeightAdded(e.kind, p.weightGrams)),
    ))
      measure,
];

String measureName(Measure measure, Kind kind) => switch (measure) {
  Measure.weight when kind == Kind.bodyweightAssisted => 'Least help',
  Measure.weight when kind == Kind.bodyweightAdded => 'Added weight',
  Measure.weight => 'Heaviest set',
  Measure.oneRepMax => 'What you could lift once',
  Measure.volume => 'Everything together',
  Measure.reps => 'Most reps',
  Measure.time => 'Longest',
  Measure.distance => 'Furthest',
};

/// What a measure is, where its name does not say it.
String? measureAbout(Measure measure) => switch (measure) {
  Measure.oneRepMax => 'Worked out from weight and reps',
  Measure.volume => 'Weight times reps of the whole day',
  _ => null,
};

/// With assistance, less is better.
bool lowerIsBetter(Measure measure, Kind kind) => measure == Measure.weight && kind == Kind.bodyweightAssisted;

String weightText(int grams) {
  final pounds = settings.value.pounds;
  return '${formatWeight(grams, pounds: pounds)} ${weightUnit(pounds: pounds)}';
}

/// A weight that was worked out, not lifted: to the half kilogram or the pound.
String aboutWeight(int grams) {
  final step = settings.value.pounds ? gramsPerPound : 500.0;
  return weightText(((grams / step).round() * step).round());
}

String measureText(Measure measure, Exercise e, int value) => switch (measure) {
  Measure.weight || Measure.volume => weightText(value),
  Measure.oneRepMax => aboutWeight(value),
  Measure.reps => plural(value, 'rep'),
  Measure.time => formatSeconds(value),
  Measure.distance =>
    '${formatDistance(value, miles: settings.value.miles, short: isLoadedCarry(e))} '
        '${distanceUnit(miles: settings.value.miles, short: isLoadedCarry(e))}',
};

/// A value as it stands, where [measureText] also writes differences: added weight has its plus, and
/// a day with none says so.
String valueText(Measure measure, Exercise e, int value) {
  if (measure != Measure.weight || e.kind != Kind.bodyweightAdded) return measureText(measure, e, value);
  return value == 0 ? 'no weight' : '+${measureText(measure, e, value)}';
}

/// "3 October", with the year when that is not this year.
String shortDay(int ms, DateTime now) {
  final day = dayOf(ms);
  return '${day.day} ${monthName(day, now)}';
}

bool _thisMonth(int ms, DateTime now) {
  final day = dayOf(ms);
  return day.year == now.year && day.month == now.month;
}

/// How the latest of [points] compares with the first: "5 kg more than in October", or with [help],
/// where less is better, "5 kg less help than in October". A month before this one is named alone,
/// a day of this month in full. [by] writes the difference where that is not how a value is written.
/// Null with fewer than two points.
String? changeText(
  List<Point> points,
  String Function(int) format,
  DateTime now, {
  bool help = false,
  String Function(int)? by,
}) {
  if (points.length < 2) return null;
  final first = points.first, last = points.last;
  final then = _thisMonth(first.ms, now) ? 'on ${shortDay(first.ms, now)}' : 'in ${monthName(dayOf(first.ms), now)}';
  // Alike as written is alike.
  if (format(first.value) == format(last.value)) return '${help ? 'the same help' : 'the same'} as $then';
  final difference = last.value - first.value;
  final said = (by ?? format)(difference.abs());
  return '$said ${difference < 0 ? 'less' : 'more'}${help ? ' help' : ''} than $then';
}

/// The start of a range of [months] ending now; 0 means all of it.
int rangeStart(int months, DateTime now) =>
    months == 0 ? 0 : DateTime(now.year, now.month - months, now.day).millisecondsSinceEpoch;

const ranges = {3: '3 months', 12: '1 year', 0: 'All'};

/// Where a comparison starts: "October", or "3 December" for a day of this month.
String sinceText(int ms, DateTime now) => _thisMonth(ms, now) ? shortDay(ms, now) : monthName(dayOf(ms), now);

/// What was gained or lost from the first of [points] to the latest, "+7.5 kg", or null
/// with nothing to compare.
String? gainText(List<Point> points, String Function(int) format) {
  if (points.length < 2) return null;
  final difference = points.last.value - points.first.value;
  final by = format(difference.abs());
  // Alike as written is alike.
  if (format(points.first.value) == format(points.last.value)) return null;
  return '${difference > 0 ? '+' : '−'}$by';
}
