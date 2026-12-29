/// How exercises and routines are written.
library;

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

/// A rough length: each set and its rest, plus time to set up each exercise. To 5 minutes.
int routineMinutes(Routine routine) {
  var total = 0;
  for (final exercise in routine.exercises) {
    total += 150;
    for (final set in exercise.sets) {
      total += 45 + set.restS;
    }
  }
  return (total / 300).round().clamp(1, 1000) * 5;
}

/// The main muscles a routine trains, in the order it gets to them.
String routineMuscles(Routine routine, Map<String, Exercise> exercises) => {
  for (final e in routine.exercises)
    if (mainMuscle(exercises[e.exerciseId]!) case final muscle when muscle.isNotEmpty)
      capitalised(muscle.toLowerCase()),
}.take(3).join(', ');

/// The picture that stands for a routine: that of its first exercise.
String? routinePicture(Routine routine, Map<String, Exercise> exercises) =>
    routine.exercises.isEmpty ? null : pictureId(exercises[routine.exercises.first.exerciseId]!);

String routineSummary(Routine routine) => routine.exercises.isEmpty
    ? 'No exercises'
    : '${plural(routine.exercises.length, 'exercise')}, about ${routineMinutes(routine)} min';
