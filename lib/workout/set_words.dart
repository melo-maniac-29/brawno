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
  Field.reps => isOneSided(e.id) ? 'reps\neach side' : 'reps',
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
  Field.reps => isOneSided(e.id) ? 'reps each side' : 'reps',
  Field.duration => isOneSided(e.id) ? 'time each side' : 'time',
  Field.distance => Amount(e, field).unit,
};

/// What a plus or minus changes.
String changes(Exercise e, Field field) => switch (field) {
  Field.weight => e.kind == Kind.bodyweightAssisted ? 'help' : 'weight',
  Field.reps => 'reps',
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
        Field.reps => '$number ${number == 1 ? 'rep' : 'reps'}',
        _ => '${Amount(e, field).text(number)} ${spoken ? spokenUnit(e, field) : unitOf(e, field)}',
      },
].join(', ');

/// The row beside the marks: "Set 3 of 3, drop set". Empty for the only set of an exercise.
String setRow(List<WorkoutSet> sets, int at) {
  final name = setName(sets, at);
  return switch (sets[at].setType) {
    SetType.drop when name.isNotEmpty => '$name, drop set',
    SetType.failure when name.isNotEmpty => '$name, to the limit',
    SetType.drop => 'Drop set',
    SetType.failure => 'To the limit',
    _ => name,
  };
}

/// Sets already done, as everywhere: "45 kg: 10, 10, 9". Sets of another weight stand after a
/// semicolon.
String doneLine(Exercise e, List<Values> sets) {
  final fields = fieldsFor(e);
  if (fields.length == 2 && fields.first == Field.weight && fields.last == Field.reps) {
    final groups = <(int?, List<String>)>[];
    for (final v in sets) {
      if (v.reps == null) continue;
      if (groups.isEmpty || groups.last.$1 != v.weightGrams) groups.add((v.weightGrams, []));
      groups.last.$2.add('${v.reps}');
    }
    return [
      for (final (weight, reps) in groups)
        weight == null
            ? reps.join(', ')
            : '${formatWeight(weight, pounds: _pounds)} ${unitOf(e, Field.weight)}: ${reps.join(', ')}',
    ].join('; ');
  }
  if (fields.length == 1) {
    return [
      for (final v in sets)
        if (Amount(e, fields.single).of(v) case final number?) Amount(e, fields.single).text(number),
    ].join(', ');
  }
  return [for (final v in sets) setLine(e, v)].where((line) => line.isNotEmpty).join('; ');
}

/// What stands under the numbers of the set at [at]: what kind of set it is, or what was done last
/// time.
String underNumbers(WorkoutExercise row, int at) {
  final e = row.exercise;
  switch (row.sets[at].setType) {
    case SetType.warmUp:
      return 'Easy and slow. It only wakes the muscles.';
    case SetType.drop:
      return 'Straight on, without rest.';
    case SetType.failure:
      return 'As many as you can with good form.';
    case SetType.normal:
  }
  final last = doneLine(e, [
    for (final set in row.sets)
      if (set.setType == SetType.normal) ?set.previous,
  ]);
  if (e.kind == Kind.bodyweightReps) return last.isEmpty ? 'Body weight.' : 'Body weight. Last time $last';
  return last.isEmpty ? '' : 'Last time $last';
}

/// Why more weight, or less help, is offered. Where the step is not one a bar takes, as after a
/// change of unit, it names the weight.
String reasonFor(Exercise e, StepUp step) {
  final reps = step.lastReps.toSet();
  final said = reps.length == 1 ? '${reps.single} every time.' : 'You reached the top.';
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
String headingName(Workout workout, Exercise e) {
  final short = listName(e);
  final twin = workout.exercises.any((r) => r.exercise.id != e.id && listName(r.exercise) == short);
  return twin ? e.name : short;
}
