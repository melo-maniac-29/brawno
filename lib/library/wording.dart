/// How exercises and routines are written.
library;

import 'dart:math';

import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:fit_app/ui/format.dart';

Future<Map<String, Exercise>> exercisesById(Iterable<String> ids) async {
  final found = await Future.wait([for (final id in ids.toSet()) store.exercise(id: id)]);
  return {for (final e in found) e.id: e};
}

/// The picture and 3D of an exercise: its own, or the movement it borrows.
String pictureId(Exercise e) => e.clipId ?? e.id;

String mainMuscle(Exercise e) => e.muscles.isEmpty ? '' : e.muscles.reduce((a, b) => b.share > a.share ? b : a).name;

/// A muscle as it is written on screen: "Upper back". The data has "Upper Back".
String muscleName(String stored) => stored.isEmpty ? '' : stored[0] + stored.substring(1).toLowerCase();

/// "Chest, front delts, triceps"
String muscleText(List<MuscleShare> muscles) =>
    [for (final (i, m) in muscles.indexed) i == 0 ? muscleName(m.name) : m.name.toLowerCase()].join(', ');

/// Time to get ready for an exercise, by what it needs.
int _setUpSeconds(Exercise e) {
  int of(String equipment) => switch (equipment) {
    'Barbell' || 'EZ bar' || 'Trap bar' || 'Rack' || 'Landmine' => 150,
    'Machine' || 'Cable' || 'Smith machine' || 'Sled' => 120,
    'No equipment' => 30,
    _ => 60,
  };
  return e.equipment.isEmpty ? 60 : e.equipment.map(of).reduce(max);
}

/// Exercises done one arm or leg at a time, as their names in the catalogue say.
final _oneSide = RegExp(
  'single-arm|single-leg|unilateral|split-squat|side-plank|pistol|kickstand|suitcase|'
  'lunge|cossack|dead-bug|bird-dog|pallof|wood-chop',
);

/// Others done for one side and then the other, which their names do not say.
const _oneSideToo = {
  '90-90-hip-switches',
  'adductor-groin-stretch',
  'banded-clamshell',
  'bicycle-crunches',
  'bodyweight-hip-abduction',
  'cable-kickback',
  'fire-hydrants',
  'half-kneeling-hip-flexor-rock',
  'hip-circles',
  'leg-swings-front-to-back',
  'open-book-rotation',
  'pilates-mermaid',
  'quadruped-bent-knee-hip-extension',
  'quadruped-thoracic-rotation',
  'seated-figure-four-stretch',
  'seated-lateral-neck-flexion-hold',
  'seated-wrist-extensor-stretch',
  'seated-wrist-flexor-stretch',
  'shoulder-across-the-chest-stretch',
  'standing-cable-hip-abduction',
  'standing-hamstring-stretch',
  'standing-quad-stretch',
  'standing-wall-shoulder-opening-stretch',
  'suspension-half-kneeling-hip-flexor-stretch',
  'suspension-hamstring-stretch',
  'wall-calf-stretch',
  'worlds-greatest-stretch',
};

/// Whether it is done for one side and then for the other.
bool isOneSided(String id) => _oneSide.hasMatch(id) || _oneSideToo.contains(id);

/// The work of one set: three seconds a rep, in the middle of its range, or its time.
int _workSeconds(PlannedSet set) {
  if (set.target.durationS case final held?) return held;
  final reps = set.target.reps;
  if (reps == null) return set.target.distanceM == null ? 30 : 60;
  return ((reps + (set.repsMax ?? reps)) * 3 / 2).round();
}

/// A rough length: for each exercise its set-up, its sets on each side and their rests. To 5 minutes.
int routineMinutes(Routine routine, Map<String, Exercise> exercises) => sessionMinutes([
  for (final entry in routine.exercises)
    (
      id: entry.exerciseId,
      exercise: exercises[entry.exerciseId]!,
      work: entry.sets.fold(0, (total, set) => total + _workSeconds(set)),
      rest: entry.sets.fold(0, (total, set) => total + set.restS),
    ),
]);

/// [routineMinutes] of each exercise's seconds of work and rest. [exercise] is null for one this
/// phone does not know, such as the author's own.
int sessionMinutes(Iterable<({String id, Exercise? exercise, int work, int rest})> entries) {
  var total = 0;
  for (final e in entries) {
    final sides = isOneSided(e.id) ? 2 : 1;
    total += (e.exercise == null ? 60 : _setUpSeconds(e.exercise!)) + e.work * sides + e.rest;
  }
  return (total / 300).round().clamp(1, 1000) * 5;
}

/// What a routine is about: its workout part, or all of it where there is none.
List<RoutineExercise> mainPart(Routine routine) {
  final work = [
    for (final e in routine.exercises)
      if (e.section == Section.workout) e,
  ];
  return work.isEmpty ? routine.exercises : work;
}

/// The main muscles a routine trains, in the order it gets to them.
String routineMuscles(Routine routine, Map<String, Exercise> exercises) => {
  for (final e in mainPart(routine))
    if (mainMuscle(exercises[e.exerciseId]!) case final muscle when muscle.isNotEmpty)
      capitalised(muscle.toLowerCase()),
}.take(3).join(', ');

/// The picture that stands for a routine: that of the first exercise of its workout.
String? routinePicture(Routine routine, Map<String, Exercise> exercises) =>
    routine.exercises.isEmpty ? null : pictureId(exercises[mainPart(routine).first.exerciseId]!);

/// [routineMuscles], unless that only says the routine's name again.
String muscleLine(Routine routine, Map<String, Exercise> exercises) {
  final muscles = routineMuscles(routine, exercises);
  return muscles.toLowerCase() == routine.name.toLowerCase() ? '' : muscles;
}

String routineSummary(Routine routine, Map<String, Exercise> exercises) => routine.exercises.isEmpty
    ? 'No exercises'
    : '${plural(mainPart(routine).length, 'exercise')}, about ${routineMinutes(routine, exercises)} min';
