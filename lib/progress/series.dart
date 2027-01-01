/// The values of an exercise or of body weight over time, and what they say.
library;

import 'dart:math';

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
    Kind.weightReps => const [Measure.weight, Measure.oneRepMax, Measure.volume, Measure.reps],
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
  Measure.oneRepMax => 'Best single lift, a guess',
  Measure.volume => 'All weight lifted',
  Measure.reps => 'Most times',
  Measure.time => 'Longest',
  Measure.distance => 'Furthest',
};

/// What a measure is, where its name does not say it.
String? measureAbout(Measure measure) => switch (measure) {
  Measure.oneRepMax => 'Worked out from weight and times',
  Measure.volume => 'All weight lifted that day',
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
  Measure.reps => plural(value, 'time'),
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

/// What the guess is, said once under its graph.
String get guessAbout =>
    'If you lift ${weightText(settings.value.pounds ? 90 * gramsPerPound.round() : 40000)} 8 times, you could lift about '
    '${weightText(settings.value.pounds ? 115 * gramsPerPound.round() : 50000)} once. That is a guess from a formula. '
    'It is good for comparing you with you.';

/// Whole calendar days from one moment to a later one: a clock change makes none shorter.
int daysBetween(int fromMs, int toMs) {
  DateTime utc(int ms) {
    final day = dayOf(ms);
    return DateTime.utc(day.year, day.month, day.day);
  }

  return utc(toMs).difference(utc(fromMs)).inDays;
}

/// One flat top of a hill: the best of one week or month, from its first workout in it to its last.
typedef Top = ({int from, int to, int value});

/// The tops of the hill through [points], oldest first, in stretches with no break between them. A
/// break is [rest] days or more without a workout.
List<List<Top>> hillOf(List<Point> points, {required bool byMonth, bool lower = false, int rest = 21}) {
  Object bucket(int ms) {
    final day = dayOf(ms);
    return byMonth ? (day.year, day.month) : weekStart(day);
  }

  final stretches = <List<Top>>[];
  Object? open;
  int? last;
  for (final p in points) {
    final broken = last == null || daysBetween(last, p.ms) >= rest;
    if (broken) stretches.add([]);
    final of = bucket(p.ms);
    final tops = stretches.last;
    if (!broken && of == open) {
      final top = tops.last;
      tops.last = (from: top.from, to: p.ms, value: (lower ? min : max)(top.value, p.value));
    } else {
      tops.add((from: p.ms, to: p.ms, value: p.value));
    }
    open = of;
    last = p.ms;
  }
  return stretches;
}

/// The value at the foot of a drawing: the lowest less a tenth of the spread, down to a whole
/// [step]. With [lower], where less is better, the most and a tenth more, up to a whole step.
int groundOf(List<Point> points, int step, {bool lower = false}) {
  var low = points.first.value, high = points.first.value;
  for (final p in points) {
    low = min(low, p.value);
    high = max(high, p.value);
  }
  final under = (high - low) ~/ 10;
  if (lower) {
    final foot = ((high + under) / step).ceil() * step;
    return foot > high ? foot : foot + step;
  }
  final foot = ((low - under) / step).floor() * step;
  return max(0, foot < low ? foot : foot - step);
}

/// The step the foot of a graph of [measure] is rounded to.
int groundStep(Measure measure) => switch (measure) {
  Measure.weight || Measure.oneRepMax || Measure.volume => settings.value.pounds ? (5 * gramsPerPound).round() : 5000,
  Measure.reps => 1,
  Measure.time => 5,
  Measure.distance => 10,
};

typedef Compared = ({String said, bool up});

/// The best set of the first two weeks of [points] against the best of the last two, as one
/// sentence. Null with fewer than three workouts over two weeks, and where it is less now: what is
/// less is not compared. [Compared.up] says it went up.
Compared? thenAndNow(Exercise e, Measure measure, List<ProgressPoint> points, DateTime now, {bool ended = false}) {
  final of = [
    for (final p in points)
      if (_valueOf(p, measure) != null) p,
  ];
  if (of.length < 3) return null;
  final first = of.first.startedMs, latest = of.last.startedMs;
  if (daysBetween(first, latest) < 14) return null;
  final help = lowerIsBetter(measure, e.kind);
  int times(ProgressPoint p) => measure == Measure.weight ? p.weightReps ?? 0 : 0;
  int better(ProgressPoint a, ProgressPoint b) {
    final by = (_valueOf(a, measure)! - _valueOf(b, measure)!) * (help ? -1 : 1);
    return by != 0 ? by : times(a) - times(b);
  }

  // Of equals, the first of the early ones and the last of the late ones.
  final then = of.where((p) => daysBetween(first, p.startedMs) < 14).reduce((a, b) => better(b, a) > 0 ? b : a);
  final later = of
      .where((p) => daysBetween(first, p.startedMs) >= 14 && daysBetween(p.startedMs, latest) < 14)
      .reduce((a, b) => better(b, a) >= 0 ? b : a);

  String said(ProgressPoint p) => valueText(measure, e, _valueOf(p, measure)!);
  // Of a time that is [ended], nothing is said to be so now.
  final recent = !ended && daysBetween(latest, now.millisecondsSinceEpoch) < 14;
  final a = dayOf(then.startedMs), b = dayOf(later.startedMs);
  final oneMonth = !recent && a.year == b.year && a.month == b.month;
  String when(int ms) =>
      oneMonth || _thisMonth(ms, now) ? 'on ${shortDay(ms, now)}' : 'in ${monthName(dayOf(ms), now)}';
  final was = '${said(then)}${help ? ' of help' : ''}';
  final reps = times(later);
  if (said(then) == said(later)) {
    if (reps > times(then)) {
      return (
        said:
            '$was, ${plural(times(then), 'time')} ${when(then.startedMs)}. '
            '${plural(reps, 'time')} ${recent ? 'now' : when(later.startedMs)}.',
        up: true,
      );
    }
    if (reps < times(then)) return null;
    return (said: '$was, ${reps > 0 ? '${plural(reps, 'time')}, ' : ''}as ${when(then.startedMs)}.', up: false);
  }
  if (better(later, then) < 0) return null;
  return (said: '$was ${when(then.startedMs)}, ${said(later)} ${recent ? 'now' : when(later.startedMs)}.', up: true);
}

/// [said] with each number held to its unit, so a line never breaks between them.
String bound(String said) => said
    .replaceAll(RegExp(r'(?<=\d) (?=(kg|lb|km|mi|m|h|min|times?|weeks?|days?|workouts?|sets?)\b)'), '\u00a0')
    // Hours and their minutes are one number.
    .replaceAll(RegExp(r'(?<=\d\u00a0h) (?=\d)'), '\u00a0');
