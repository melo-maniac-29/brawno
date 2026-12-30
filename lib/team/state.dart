/// What the running workout says to the others.
library;

import 'dart:math' show max, min;

import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/team/wire.dart';

/// Where each row of [workout] stands in the team's routine: the place of the same exercise, or else
/// the place it has in the workout if that is free, or else beyond the routine.
///
/// [rows] say what was planned; [places] is the routine's exercise at each place, by its id on this
/// phone.
Map<int, int> placesOf(Workout workout, List<RunningRow> rows, List<String> places) {
  final planned = <int, String>{for (final r in rows) r.slot: r.planned};
  final slots = {for (final r in rows) r.slot}.toList();
  final at = <int, int>{};
  final taken = <int>{};
  for (final slot in slots) {
    for (var i = 0; i < places.length; i++) {
      if (places[i] == planned[slot] && taken.add(i)) {
        at[slot] = i;
        break;
      }
    }
  }
  var beyond = places.length;
  for (final (i, slot) in slots.indexed) {
    if (at.containsKey(slot)) continue;
    at[slot] = i < places.length && taken.add(i) ? i : beyond++;
  }
  return {for (final r in rows) r.id: at[r.slot]!};
}

/// The whole state of [workout]. [wire] names an exercise so that the others know it.
TeamState stateOf(
  Workout workout,
  List<RunningRow> rows,
  List<String> places,
  String Function(Exercise exercise) wire, {
  required bool hideWeights,
  required int nowMs,
  int offsetMs = 0,
}) {
  final at = placesOf(workout, rows, places);
  final counted = <int, int>{};
  final done = <TeamDone>[];
  (WorkoutExercise, int, int)? current;
  WorkoutExercise? last;
  var sets = 0, finished = 0;
  final trained = workout.exercises.any((e) => e.section != Section.warmUp && e.sets.any((s) => s.doneAtMs != null));
  for (final row in workout.exercises) {
    final place = at[row.id];
    if (place == null) continue;
    final first = counted[place] ?? 0;
    counted[place] = first + row.sets.length;
    final there = <TeamSet>[];
    for (final (i, set) in row.sets.indexed) {
      // A skipped set is not waited for, nor a warm-up that was passed by.
      final over = row.skipped || trained && row.section == Section.warmUp;
      if (!over || set.doneAtMs != null) sets++;
      if (set.id == workout.currentSet) current = (row, place, first + i);
      if (set.doneAtMs == null) continue;
      finished++;
      last = row;
      final v = set.values;
      // The most the service takes. Nobody lifts more, and a slip must not stop the others' view.
      int? most(int? value, int limit) => value == null ? null : min(value, limit);
      there.add(
        TeamSet(
          min(first + i, 99),
          weightG: hideWeights ? null : most(v.weightGrams, 2000000),
          reps: most(v.reps, 10000),
          seconds: most(v.durationS, 86400),
          metres: most(v.distanceM, 1000000),
        ),
      );
    }
    if (there.isEmpty || place > 99 || done.length == 40) continue;
    final same = place < places.length && places[place] == row.exercise.id;
    done.add(TeamDone(place, there, swapped: same ? null : wire(row.exercise)));
  }
  final row = current?.$1 ?? last ?? workout.exercises.firstOrNull;
  final place = current?.$2 ?? (row == null ? null : at[row.id]) ?? 0;
  final of = counted[place] ?? 0;
  final resting = workout.rest != null && workout.rest!.endsAtMs > nowMs;
  final same = row == null || (place < places.length && places[place] == row.exercise.id);
  return TeamState(
    exercise: min(place, 99),
    set: min(current?.$3 ?? max(of - 1, 0), 99),
    of: min(of, 100),
    restUntil: resting ? workout.rest!.endsAtMs + offsetMs : null,
    finished: sets > 0 && finished == sets,
    doing: same ? null : wire(row.exercise),
    hideWeights: hideWeights,
    exercises: done,
  );
}
