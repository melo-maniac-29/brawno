import 'package:fit_app/app.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/format.dart';

/// One field of one exercise in the chosen units.
class Amount {
  Amount(this.exercise, this.field);
  final Exercise exercise;
  final Field field;

  /// Carries are short, so they stay in metres.
  bool get _metres => isLoadedCarry(exercise);
  bool get _pounds => settings.value.pounds;
  bool get _miles => settings.value.miles;

  String get unit => switch (field) {
    Field.weight => switch (exercise.kind) {
      Kind.bodyweightAdded => '${weightUnit(pounds: _pounds)} added',
      Kind.bodyweightAssisted => '${weightUnit(pounds: _pounds)} help',
      _ => weightUnit(pounds: _pounds),
    },
    Field.reps => 'reps',
    Field.duration => 'time',
    Field.distance => distanceUnit(miles: _miles, short: _metres),
  };

  int? of(Values v) => switch (field) {
    Field.weight => v.weightGrams,
    Field.reps => v.reps,
    Field.duration => v.durationS,
    Field.distance => v.distanceM,
  };

  Values put(Values v, int? n) => Values(
    weightGrams: field == Field.weight ? n : v.weightGrams,
    reps: field == Field.reps ? n : v.reps,
    durationS: field == Field.duration ? n : v.durationS,
    distanceM: field == Field.distance ? n : v.distanceM,
  );

  /// The number only; a dash when there is none.
  String text(int? n) => n == null
      ? '–'
      : switch (field) {
          Field.weight => formatWeight(n, pounds: _pounds),
          Field.reps => '$n',
          Field.duration => formatSeconds(n),
          Field.distance => formatDistance(n, miles: _miles, short: _metres),
        };

  /// One press of minus ([by] -1) or plus (1).
  int step(int? n, int by) {
    switch (field) {
      case Field.weight:
        final gramsPerUnit = _pounds ? gramsPerPound : 1000.0;
        final changed = (n ?? 0) / gramsPerUnit + by * (_pounds ? 5 : 2.5);
        // Shown with two decimals, so keep the number that is shown.
        return ((changed * 100).round() / 100 * gramsPerUnit).round().clamp(0, 1000000);
      case Field.reps:
        return ((n ?? 0) + by).clamp(1, 9999);
      case Field.duration:
        return ((n ?? 0) + by * 5).clamp(1, 86400);
      case Field.distance:
        return ((n ?? 0) + by * (_metres ? 10 : (_miles ? metresPerMile : 1000) / 10)).round().clamp(0, 1000000);
    }
  }

  /// The stored number for what was typed, or null to keep the old one.
  int? parse(String typed) {
    int? positive(int? n) => n == null || n < 1 ? null : n;
    return switch (field) {
      Field.weight => parseWeight(typed, pounds: _pounds),
      Field.reps => positive(parseReps(typed)),
      Field.duration => positive(parseTime(typed)),
      Field.distance => parseDistance(typed, miles: _miles, short: _metres),
    };
  }
}

/// A set in a few characters: `22.5 × 10`, `0:45`, `400 m, 1:30`, or a dash.
/// With [units], weights say which: `22.5 kg × 10`.
String describeValues(Exercise e, Values? v, {bool units = false}) {
  final text = v == null
      ? ''
      : setText(
          e.kind,
          v,
          pounds: settings.value.pounds,
          miles: settings.value.miles,
          units: units,
          carry: isLoadedCarry(e),
        );
  return text.isEmpty ? '–' : text;
}

/// Why more weight, or less help, is offered: "Last time 3 × 10. Try 2.5 kg more." Where the step
/// is not one a bar takes, as after a change of unit, it names the weight: "Try 147.5 lb."
String stepUpText(Exercise e, StepUp step) {
  final reps = step.lastReps.toSet();
  final done = reps.length == 1 ? '${step.lastReps.length} × ${reps.single}' : step.lastReps.join(', ');
  final pounds = settings.value.pounds;
  final grams = step.stepGrams.toInt(), less = grams < 0;
  // Half a kilo or 2.5 lb, give or take the whole grams it is kept in.
  final grains = grams.abs() / (pounds ? gramsPerPound * 2.5 : 500);
  final clean = (grains - grains.round()).abs() < 0.01;
  final shown = clean ? grams.abs() : step.lastWeightGrams.toInt() + grams;
  final weight = '${formatWeight(shown, pounds: pounds)} ${weightUnit(pounds: pounds)}';
  final say = clean ? '$weight ${less ? 'less help' : 'more'}' : '$weight${less ? ' of help' : ''}';
  return 'Last time $done. Try $say.';
}

/// Whether a set of it says little without a weight. Added weight and help may rightly be none.
bool needsWeight(Exercise e) => e.kind == Kind.weightReps || isLoadedCarry(e);

/// Whether nothing is known from an earlier workout for any set of this exercise.
bool isFirstTime(WorkoutExercise row) => row.sets.every((s) => s.previous == null);
