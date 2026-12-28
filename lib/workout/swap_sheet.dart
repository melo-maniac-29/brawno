import 'package:fit_app/library/exercise_picker.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/set_dock.dart';
import 'package:material_ui/material_ui.dart';

/// Offers the routine's alternatives, then any exercise, for today only.
Future<void> showSwapSheet(BuildContext context, WorkoutExercise row) async {
  final chosen = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _SwapSheet(row),
  );
  if (chosen == null) return;
  var id = chosen;
  if (id.isEmpty) {
    if (!context.mounted) return;
    final picked = await pickExercises(context, single: true);
    if (picked.isEmpty) return;
    id = picked.first;
  }
  await live.swap(row.id, id);
}

class _SwapSheet extends StatefulWidget {
  const _SwapSheet(this.row);
  final WorkoutExercise row;

  @override
  State<_SwapSheet> createState() => _SwapSheetState();
}

class _SwapSheetState extends State<_SwapSheet> {
  late final Future<List<(Exercise, String)>> _alternatives = _load();

  Future<List<(Exercise, String)>> _load() async {
    final here = {for (final e in live.workout!.exercises) e.exercise.id};
    return [
      for (final id in widget.row.alternatives)
        if (!here.contains(id)) await _describe(id),
    ];
  }

  Future<(Exercise, String)> _describe(String id) async {
    final exercise = await store.exercise(id: id);
    final last = await store.exerciseHistory(exerciseId: id, limit: 1);
    final set = last.firstOrNull?.sets.firstOrNull;
    return (exercise, set == null ? 'Not done before' : 'Last time ${describeValues(exercise, set, units: true)}');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final dim = text.bodyMedium!.copyWith(color: c.dim);
    final bench = widget.row.exercise.name.toLowerCase().contains('bench');
    final line = BoxDecoration(
      border: Border(top: BorderSide(color: c.line)),
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(0, 16, 0, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(bench ? 'Bench taken?' : 'Machine taken?', style: text.titleMedium),
                      Text('Swap it just for today', style: dim),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                TextAction('Cancel', () => Navigator.pop(context)),
              ],
            ),
          ),
          FutureBuilder(
            future: _alternatives,
            builder: (context, loaded) {
              if (loaded.hasError) {
                return Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(errorText(loaded.error!), style: TextStyle(color: c.hotText)),
                );
              }
              return Column(
                children: [
                  for (final (exercise, note) in loaded.data ?? const <(Exercise, String)>[])
                    InkWell(
                      onTap: () => Navigator.pop(context, exercise.id),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 124),
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 7),
                        decoration: line,
                        child: Row(
                          children: [
                            SizedBox(width: 120, height: 110, child: ExerciseImage(exercise.id)),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(exercise.name, style: text.titleMedium),
                                  Text(note, style: dim),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          DecoratedBox(
            decoration: line,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextAction('Choose another exercise', () => Navigator.pop(context, '')),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
