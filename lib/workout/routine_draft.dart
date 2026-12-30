import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/workout/sections.dart';
import 'package:material_ui/material_ui.dart' show UniqueKey;

/// One planned set while it is being edited.
class SetDraft {
  SetDraft({required this.type, required this.rest, this.grams, this.reps, this.repsMax, this.duration, this.distance});

  SetDraft.of(PlannedSet s)
    : type = s.setType,
      rest = s.restS,
      grams = s.target.weightGrams,
      reps = s.target.reps,
      repsMax = s.repsMax,
      duration = s.target.durationS,
      distance = s.target.distanceM;

  SetType type;
  int rest;
  int? grams, reps, repsMax, duration, distance;
  final key = UniqueKey();

  SetDraft copy() => SetDraft(
    type: type,
    rest: rest,
    grams: grams,
    reps: reps,
    repsMax: repsMax,
    duration: duration,
    distance: distance,
  );

  /// What it asks, without its rest.
  (int?, int?, int?, int?, int?) get numbers => (grams, reps, repsMax == reps ? null : repsMax, duration, distance);

  PlannedSet get planned => PlannedSet(
    setType: type,
    restS: rest,
    target: Values(weightGrams: grams, reps: reps, durationS: duration, distanceM: distance),
    // A range that only repeats its start is not a range.
    repsMax: repsMax == reps ? null : repsMax,
  );
}

/// What a routine asks of an exercise: "3 sets of 8 to 12", without its warm-up sets, or "5 min"
/// for one of the warm-up or the stretch.
String workSummary(Exercise e, RoutineExercise entry) => entry.section != Section.workout
    ? aroundText(e, entry.sets)
    : ExerciseDraft(e, [
        for (final s in entry.sets)
          if (s.setType != SetType.warmUp) SetDraft.of(s),
      ]).summary;

class ExerciseDraft {
  ExerciseDraft(
    this.exercise,
    this.sets, {
    this.notes = '',
    List<Exercise>? alternatives,
    this.section = Section.workout,
  }) : alternatives = alternatives ?? [];

  final Exercise exercise;
  final List<SetDraft> sets;
  Section section;
  String notes;
  final List<Exercise> alternatives;
  final key = UniqueKey();

  /// The sets that are worked: all but the warm-up sets.
  Iterable<SetDraft> get work => sets.where((s) => s.type != SetType.warmUp);

  /// Whether "Sets" and "Reps" say it all: every worked set is a usual one with the same numbers.
  bool get alike => work.every((s) => s.type == SetType.normal) && work.map((s) => s.numbers).toSet().length <= 1;

  /// "1 warm-up set, then 2 × 10 to 12".
  String get line {
    if (section != Section.workout) return summary;
    final warm = sets.length - work.length;
    final worked = ExerciseDraft(exercise, work.toList()).summary.replaceFirst(RegExp(r' sets? of '), ' × ');
    if (warm == 0) return worked;
    final first = plural(warm, 'warm-up set');
    return work.isEmpty ? first : '$first, then $worked';
  }

  /// "3 sets of 8 to 12" when they are all alike, otherwise "3 sets".
  String get summary {
    if (section != Section.workout) return aroundText(exercise, [for (final s in sets) s.planned]);
    final count = plural(sets.length, 'set');
    final each = {
      for (final s in sets)
        if (exercise.kind case Kind.duration || Kind.distanceDuration)
          s.duration == null ? '' : formatSeconds(s.duration!)
        else if (s.reps != null)
          s.repsMax == null || s.repsMax == s.reps ? '${s.reps}' : '${s.reps} to ${s.repsMax}'
        else
          '',
    };
    return each.length == 1 && each.single.isNotEmpty ? '$count of ${each.single}' : count;
  }
}
