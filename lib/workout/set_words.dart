/// What the pages of a running workout say about a set.
library;

import 'package:fit_app/app.dart';
import 'package:fit_app/library/how.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/workout/amount.dart';
import 'package:fit_app/workout/set_name.dart';

bool get _pounds => settings.value.pounds;

/// The unit after a number: "kg extra", "reps" over "each side".
String unitOf(Exercise e, Field field) => switch (field) {
  Field.weight => switch (e.kind) {
    Kind.bodyweightAdded => '${weightUnit(pounds: _pounds)} extra',
    Kind.bodyweightAssisted => '${weightUnit(pounds: _pounds)} help',
    _ => weightUnit(pounds: _pounds),
  },
  Field.reps => isOneSided(e.id) ? 'times\neach side' : 'times',
  Field.duration => isOneSided(e.id) ? 'each\nside' : '',
  Field.distance => Amount(e, field).unit,
};

/// The same for a screen reader and for buttons: "kilograms of help".
String spokenUnit(Exercise e, Field field) => switch (field) {
  Field.weight => switch (e.kind) {
    Kind.bodyweightAdded => '${_pounds ? 'pounds' : 'kilograms'} extra',
    Kind.bodyweightAssisted => '${_pounds ? 'pounds' : 'kilograms'} of help',
    _ => _pounds ? 'pounds' : 'kilograms',
  },
  Field.reps => isOneSided(e.id) ? 'times each side' : 'times',
  Field.duration => isOneSided(e.id) ? 'time each side' : 'time',
  Field.distance => Amount(e, field).unit,
};

/// What a plus or minus changes.
String changes(Exercise e, Field field) => switch (field) {
  Field.weight => e.kind == Kind.bodyweightAssisted ? 'help' : 'weight',
  Field.reps => 'times',
  Field.duration => 'time',
  Field.distance => 'distance',
};

/// The numbers of a set in one line: "47.5 kg, 10 reps", "2 km, 12:00". With [spoken], units are
/// said in full.
String setLine(Exercise e, Values v, {bool spoken = false}) => [
  for (final field in fieldsFor(e))
    if (Amount(e, field).of(v) case final number?)
      switch (field) {
        Field.duration => formatSeconds(number),
        Field.reps => '$number ${number == 1 ? 'time' : 'times'}',
        _ => '${Amount(e, field).text(number)} ${spoken ? spokenUnit(e, field) : unitOf(e, field)}',
      },
].join(', ');

/// The row beside the marks: "Set 3 of 3, lighter set". Empty for the only set of an exercise.
String setRow(List<WorkoutSet> sets, int at) {
  final name = setName(sets, at);
  return switch (sets[at].setType) {
    SetType.drop when name.isNotEmpty => '$name, lighter set',
    SetType.failure when name.isNotEmpty => '$name, all you can',
    SetType.drop => 'Lighter set',
    SetType.failure => 'All you can',
    _ => name,
  };
}

/// What stands under the numbers of the set at [at]: what kind of set it is. Last time stands beside
/// each number.
String underNumbers(WorkoutExercise row, int at) => switch (row.sets[at].setType) {
  SetType.warmUp => 'Easy and slow. It only wakes the muscles.',
  SetType.drop => 'Straight on, without rest.',
  SetType.failure => 'As many as you can with good form.',
  SetType.normal => row.exercise.kind == Kind.bodyweightReps ? 'Body weight.' : '',
};

/// The weight a step leads to.
int nextGrams(StepUp step) => (step.lastWeightGrams + step.stepGrams).toInt();

/// Why the next weight is due, from the sets of last time: "You did all 10, three times." The same
/// words wherever the app gives that reason. Only exercises counted in times get a next weight.
String reachedWords(Exercise e, List<int> reps) {
  if (reps.isEmpty || reps.toSet().length > 1) return 'You reached the number in every set.';
  final all = 'You did all ${reps.first}${isOneSided(e.id) ? ' each side' : ''}';
  return switch (reps.length) {
    1 => '$all.',
    2 => '$all, twice.',
    3 => '$all, three times.',
    final sets => '$all, $sets times.',
  };
}

/// Why more weight, or less help, is offered. Where the step is not one a bar takes, as after a
/// change of unit, it names the weight.
String reasonFor(Exercise e, StepUp step) {
  final said = reachedWords(e, [for (final n in step.lastReps) n.toInt()]);
  final grams = step.stepGrams.toInt(), less = grams < 0;
  // Half a kilo or 2.5 lb, give or take the whole grams it is kept in.
  final grains = grams.abs() / (_pounds ? gramsPerPound * 2.5 : 500);
  final clean = (grains - grains.round()).abs() < 0.01;
  final shown = clean ? grams.abs() : step.lastWeightGrams.toInt() + grams;
  final weight = '${formatWeight(shown, pounds: _pounds)} ${weightUnit(pounds: _pounds)}';
  final try_ = clean ? '$weight ${less ? 'less help' : 'more'}' : '$weight${less ? ' of help' : ''}';
  return '$said Try $try_.';
}

/// Whether the exercise stands on something others may be using.
bool usesAMachine(Exercise e) =>
    e.equipment.any(const {'Machine', 'Cable', 'Bench', 'Smith machine', 'Rack', 'Back extension bench'}.contains);

/// A time to be held or kept up, which the clock can count: there is one, and no distance to cover
/// instead. A warm-up on a treadmill is one.
bool isTimed(Exercise e, Values v) =>
    fieldsFor(e).contains(Field.duration) && v.durationS != null && v.distanceM == null;

/// A time as it is said: "45 seconds", "1 minute 30 seconds", "2 minutes".
String spokenTime(Duration time) {
  final minutes = time.inMinutes, seconds = time.inSeconds % 60;
  return [
    if (minutes > 0) '$minutes minute${minutes == 1 ? '' : 's'}',
    if (seconds > 0 || minutes == 0) '$seconds second${seconds == 1 ? '' : 's'}',
  ].join(' ');
}

/// The name over the numbers: the short one, and the full one where another exercise of the workout
/// has the same short one.
String headingName(Workout workout, Exercise e) => nameAmong(e, workout.exercises.map((r) => r.exercise));
