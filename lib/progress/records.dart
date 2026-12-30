/// Which records a set broke, in words. The core decides what is a record; this only says it.
library;

import 'package:fit_app/app.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

/// Which one is said when an exercise has several, the most telling first. The order a set
/// lists its own records in agrees with it.
const _telling = [
  RecordKind.heaviestWeight,
  RecordKind.leastAssistance,
  RecordKind.longestDistance,
  RecordKind.oneRepMax,
  RecordKind.setVolume,
  RecordKind.mostReps,
  RecordKind.longestDuration,
];

/// "Heaviest yet, 25 kg", for the first record of [set], or null when it broke none.
String? recordText(Exercise e, WorkoutSet set) {
  if (set.records.isEmpty) return null;
  final v = set.values;
  final units = settings.value;
  String weight() =>
      '${e.kind == Kind.bodyweightAdded ? '+' : ''}${formatWeight(v.weightGrams ?? 0, pounds: units.pounds)} '
      '${weightUnit(pounds: units.pounds)}';
  String whole() => setText(e.kind, v, pounds: units.pounds, miles: units.miles, carry: isLoadedCarry(e));
  return switch (set.records.first) {
    RecordKind.heaviestWeight => 'Heaviest yet, ${weight()}',
    RecordKind.oneRepMax => 'Best one rep max yet, from ${whole()}',
    RecordKind.setVolume => 'Most in one set yet, ${whole()}',
    RecordKind.mostReps => 'Most reps yet, ${v.reps}',
    RecordKind.leastAssistance => 'Least help yet, ${weight()}',
    RecordKind.longestDuration => 'Longest yet, ${formatSeconds(v.durationS ?? 0)}',
    RecordKind.longestDistance =>
      'Furthest yet, ${formatDistance(v.distanceM ?? 0, miles: units.miles, short: isLoadedCarry(e))} '
          '${distanceUnit(miles: units.miles, short: isLoadedCarry(e))}',
  };
}

/// "47.5 kg, before 45 kg": the record of [set] where the page already says it is a best. [before]
/// is the best of the exercise before this workout; where one number does not say it, it is left out.
String bestText(Exercise e, WorkoutSet set, List<ExerciseRecord> before) {
  final kind = set.records.first;
  final said = recordText(e, set)!;
  final value = said.substring(said.indexOf(', ') + 2).replaceFirst('from ', '');
  // Where it is not plainly the weight, what is best is named.
  final now = switch (kind) {
    RecordKind.oneRepMax => 'Best weight and reps together, $value',
    RecordKind.setVolume => 'Most lifted in one set, $value',
    RecordKind.longestDuration => 'Longest, $value',
    RecordKind.longestDistance => 'Furthest, $value',
    RecordKind.mostReps => '$value reps',
    RecordKind.leastAssistance => '$value help',
    _ => value,
  };
  final old = before.where((r) => r.kind == kind).firstOrNull;
  if (old == null) return now;
  final pounds = settings.value.pounds;
  return switch (kind) {
    RecordKind.heaviestWeight || RecordKind.leastAssistance =>
      '$now, before ${e.kind == Kind.bodyweightAdded ? '+' : ''}'
          '${formatWeight(old.set_.weightGrams ?? 0, pounds: pounds)} ${weightUnit(pounds: pounds)}',
    RecordKind.mostReps => '$now, before ${old.value}',
    _ => now,
  };
}

/// One line for each exercise of [workout] that broke a record, in the order of the workout.
List<({Exercise exercise, WorkoutSet set, String record})> newRecords(Workout workout) {
  final best = <String, ({Exercise exercise, WorkoutSet set})>{};
  for (final row in workout.exercises) {
    for (final set in row.sets) {
      if (set.records.isEmpty) continue;
      final now = best[row.exercise.id];
      final rank = _telling.indexOf(set.records.first);
      final old = now == null ? _telling.length : _telling.indexOf(now.set.records.first);
      // Of two alike, the one done later beat the other.
      if (rank < old || rank == old && (set.doneAtMs ?? 0) >= (now!.set.doneAtMs ?? 0)) {
        best[row.exercise.id] = (exercise: row.exercise, set: set);
      }
    }
  }
  return [
    for (final found in best.values)
      (exercise: found.exercise, set: found.set, record: recordText(found.exercise, found.set)!),
  ];
}

/// The new records of a whole workout: a sentence for one, a short list for more.
class NewRecords extends StatelessWidget {
  const NewRecords(this.workout, {super.key});
  final Workout workout;

  @override
  Widget build(BuildContext context) {
    final found = newRecords(workout);
    if (found.isEmpty) return const SizedBox.shrink();
    if (found.length == 1) {
      final only = found.single;
      return Say('${only.exercise.name}: ${only.record[0].toLowerCase()}${only.record.substring(1)}.');
    }
    final dim = TextStyle(color: context.colors.dim);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Say('New records in ${found.length} exercises.'),
        for (final one in found)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(one.exercise.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(one.record, style: dim),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
