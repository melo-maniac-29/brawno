/// The machine is taken: others that do without it, this one later, or any exercise.
library;

import 'package:fit_app/library/exercise_picker.dart';
import 'package:fit_app/library/how.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/sheet.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/amount.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/set_words.dart';
import 'package:material_ui/material_ui.dart';

/// The exercise after [row] in its part with a set still to do, which one can go on with.
WorkoutExercise? laterThan(Workout workout, WorkoutExercise row) {
  final at = workout.exercises.indexWhere((e) => e.id == row.id);
  final others = [...workout.exercises.skip(at + 1), ...workout.exercises.take(at)];
  return others
      .where((e) => e.section == row.section && !e.skipped && e.sets.any((s) => s.doneAtMs == null))
      .firstOrNull;
}

Future<void> showSwapSheet(BuildContext context, WorkoutExercise row) async {
  // Empty for "Choose another exercise", null for "Do it later".
  final chosen = await openSheet<({String? id})>(context, (_) => _Swap(row));
  if (chosen == null) return;
  var id = chosen.id;
  if (id == null) {
    final later = laterThan(live.workout!, row);
    if (later != null) await live.open(later);
    return;
  }
  if (id.isEmpty) {
    if (!context.mounted) return;
    final picked = await pickExercises(context, single: true);
    if (picked.isEmpty) return;
    id = picked.first;
  }
  await live.swap(row.id, id);
}

class _Swap extends StatefulWidget {
  const _Swap(this.row);
  final WorkoutExercise row;

  @override
  State<_Swap> createState() => _SwapState();
}

class _SwapState extends State<_Swap> {
  late final Future<List<(Exercise, String)>> _alternatives = _load();

  Future<List<(Exercise, String)>> _load() async {
    final row = widget.row;
    final List<Exercise> offered;
    if (usesAMachine(row.exercise)) {
      offered = await store.swapsWithout(workoutExerciseId: row.id);
    } else {
      // Nothing is taken: the plan's own swaps, close as they may be.
      final here = {for (final e in live.workout!.exercises) e.exercise.id};
      offered = [
        for (final id in row.alternatives)
          if (!here.contains(id)) await store.exercise(id: id),
      ];
    }
    return [for (final exercise in offered) await _describe(exercise)];
  }

  Future<(Exercise, String)> _describe(Exercise exercise) async {
    final set = await store.lastWorkingSet(exerciseId: exercise.id);
    return (exercise, set == null ? 'Not done before' : 'Last time ${describeValues(exercise, set, units: true)}');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final small = AppType.small.copyWith(color: c.dim);
    final later = laterThan(live.workout!, widget.row);
    return SheetPage(usesAMachine(widget.row.exercise) ? 'Machine taken?' : 'Another exercise', [
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
        child: Text('Just for today.', style: AppType.text.copyWith(color: c.dim)),
      ),
      FutureBuilder(
        future: _alternatives,
        builder: (context, loaded) {
          if (loaded.hasError) {
            return Padding(
              padding: const EdgeInsets.all(24),
              child: Text(errorText(loaded.error!), style: AppType.text.copyWith(color: c.hotText)),
            );
          }
          return Column(
            children: [
              for (final (exercise, note) in loaded.data ?? const <(Exercise, String)>[])
                SheetRow(
                  onTap: () => Navigator.pop(context, (id: exercise.id)),
                  minHeight: 92,
                  child: Row(
                    spacing: 16,
                    children: [
                      // Large words need the width.
                      SizedBox(
                        width: isBigText(context) ? 56 : 88,
                        height: isBigText(context) ? 56 : 80,
                        child: ExerciseImage(pictureId(exercise)),
                      ),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(listName(exercise), style: AppType.weight(600, 16)),
                            Text(note, style: small),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
      if (later != null)
        SheetRow(
          onTap: () => Navigator.pop(context, (id: null)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Do it later', style: AppType.weight(650, 16)),
              Text('Go on with ${listName(later.exercise)}', style: small),
            ],
          ),
        ),
      SheetRow(
        onTap: () => Navigator.pop(context, (id: '')),
        child: Text('Choose another exercise', style: AppType.weight(650, 16)),
      ),
    ]);
  }
}
