/// The whole workout: its parts and exercises, adding one, their order, and finishing.
library;

import 'package:fit_app/library/how.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/shapes.dart';
import 'package:fit_app/ui/sheet.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/sections.dart';
import 'package:fit_app/workout/set_name.dart';
import 'package:material_ui/material_ui.dart';

/// What the sheet was left for.
typedef Chosen = ({WorkoutExercise? go, bool add, bool finish});

/// "set 2 of 3", "done", "skipped", or nothing for one not begun. Working sets are counted.
String _state(WorkoutExercise row, int? current) {
  final done = row.sets.where((s) => s.doneAtMs != null).length;
  if (row.sets.isNotEmpty && done == row.sets.length) return 'done';
  if (row.skipped) return 'skipped';
  if (done == 0 && !row.sets.any((s) => s.id == current)) return '';
  final at = row.sets.indexWhere((s) => s.id == current || s.doneAtMs == null);
  return setName(row.sets, at).toLowerCase();
}

Future<Chosen?> showWorkout(BuildContext context) => openSheet<Chosen>(context, (context) => const _Workout());

class _Workout extends StatefulWidget {
  const _Workout();

  @override
  State<_Workout> createState() => _WorkoutState();
}

class _WorkoutState extends State<_Workout> {
  var _ordering = false;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: live,
    builder: (context, _) {
      final workout = live.workout;
      if (workout == null) return const SizedBox();
      final c = context.colors;
      final small = AppType.small.copyWith(color: c.dim);
      final parts = workout.exercises.any((e) => e.section != Section.workout);
      void close({WorkoutExercise? go, bool add = false, bool finish = false}) =>
          Navigator.pop(context, (go: go, add: add, finish: finish));

      Widget row(WorkoutExercise e, {Widget? handle}) {
        final current = workout.currentSet;
        final state = _state(e, current);
        final finished = e.sets.isNotEmpty && e.sets.every((s) => s.doneAtMs != null);
        final now = e.sets.any((s) => s.id == current && s.doneAtMs == null);
        return SheetRow(
          key: ValueKey(e.id),
          onTap: handle != null ? null : () => close(go: e),
          child: Row(
            spacing: 14,
            children: [
              SizedBox(
                width: 22,
                height: 14,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: finished
                        ? c.hot
                        : now
                        ? c.ink
                        : c.planned,
                    shape: const SkewBorder(),
                  ),
                ),
              ),
              // Where the words are large, the state goes under the name.
              Expanded(
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 14,
                  children: [
                    Text(listName(e.exercise), style: AppType.weight(600, 16)),
                    if (handle == null && state.isNotEmpty) Text(state, style: small),
                  ],
                ),
              ),
              ?handle,
            ],
          ),
        );
      }

      Widget part(Section section) {
        final rows = workout.exercises.where((e) => e.section == section).toList();
        if (rows.isEmpty) return const SizedBox.shrink();
        final out = rows.any((e) => e.skipped);
        final left = rows.any((e) => !e.skipped && e.sets.any((s) => s.doneAtMs == null));
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (parts)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 16,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          section == Section.warmUp ? 'Warm-up' : sectionName(section),
                          style: AppType.text.copyWith(color: c.dim),
                        ),
                      ),
                      if (section != Section.workout && !_ordering)
                        if (out)
                          QuietAction('Bring back', () => live.skipPart(section, skipped: false))
                        else if (left)
                          QuietAction('Skip it', () => live.skipPart(section, skipped: true)),
                    ],
                  ),
                ),
              ),
            if (_ordering)
              ReorderableListView(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                onReorderItem: (from, to) => live.move(rows[from].id, to - from),
                children: [
                  for (final (i, e) in rows.indexed)
                    row(
                      e,
                      handle: ReorderableDragStartListener(
                        index: i,
                        child: const SizedBox.square(dimension: 48, child: Icon(Icons.drag_handle)),
                      ),
                    ),
                ],
              )
            else
              for (final e in rows) row(e),
          ],
        );
      }

      Widget action(String label, VoidCallback onTap) => SheetRow(
        onTap: onTap,
        child: Text(label, style: AppType.weight(650, 16)),
      );

      return SheetPage(workout.name, [
        for (final section in Section.values) part(section),
        const SizedBox(height: 8),
        if (_ordering)
          action('Done', () => setState(() => _ordering = false))
        else ...[
          action('Add exercise', () => close(add: true)),
          if (workout.exercises.length > 1) action('Change order', () => setState(() => _ordering = true)),
          action('Finish now', () => close(finish: true)),
        ],
      ]);
    },
  );
}
