import 'package:fit_app/app.dart';
import 'package:fit_app/workout/amount.dart';
import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/library/exercise_picker.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/progress/records.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/shapes.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/set_dock.dart';
import 'package:fit_app/workout/swap_sheet.dart';
import 'package:material_ui/material_ui.dart';

class OtherExercise extends StatelessWidget {
  const OtherExercise(this.row, {super.key});
  final WorkoutExercise row;

  String get _progress {
    final sets = row.sets;
    final done = sets.where((s) => s.doneAtMs != null).length;
    if (sets.isEmpty) return 'No sets';
    if (done == sets.length) return 'Done';
    if (done > 0) return '$done of ${sets.length} sets done';
    final count = plural(sets.length, 'set');
    final last = [for (final s in sets) ?s.previous?.weightGrams];
    if (last.isEmpty) return count;
    final heaviest = last.reduce((a, b) => a > b ? a : b);
    final amount = Amount(row.exercise, Field.weight);
    return '$count, last time ${amount.text(heaviest)} ${amount.unit}';
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Ruled(
      minHeight: 104,
      onTap: () => live.open(row),
      child: Row(
        spacing: 16,
        children: [
          SizedBox(width: 80, height: 80, child: ExerciseImage(pictureId(row.exercise))),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(row.exercise.name, style: text.titleMedium),
                Text(_progress, style: text.bodySmall!.copyWith(color: context.colors.dim)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class CurrentExercise extends StatelessWidget {
  const CurrentExercise(this.row, {super.key, required this.first});
  final WorkoutExercise row;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final exercise = row.exercise;
    final swappable = row.sets.isEmpty || row.sets.any((s) => s.doneAtMs == null);
    // Very large text needs the whole width for the name.
    final stacked = isBigText(context);

    final name = Text(exercise.name, style: text.headlineLarge);
    final actions = Wrap(
      spacing: 8,
      children: [
        if (swappable) TextAction('Swap', () => showSwapSheet(context, row)),
        TextAction('Form', () => openExercise(context, exercise.id)),
        TextAction('More', () => _more(context)),
      ],
    );
    final figure = Semantics(
      button: true,
      label: 'See good form for ${exercise.name}',
      excludeSemantics: true,
      onTap: () => openExercise(context, exercise.id),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => openExercise(context, exercise.id),
        child: SizedBox(
          width: 168,
          height: 192,
          child: ExerciseImage(
            pictureId(exercise),
            key: ValueKey(exercise.id),
            large: true,
            moving: live.restLeft == null,
          ),
        ),
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        border: first ? null : Border(top: BorderSide(color: c.line)),
      ),
      child: Padding(
        padding: EdgeInsets.only(top: first ? 0 : 16, bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 8, 0),
              child: stacked
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        name,
                        Align(alignment: Alignment.centerRight, child: figure),
                        actions,
                      ],
                    )
                  : IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 192),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [name, actions],
                              ),
                            ),
                          ),
                          figure,
                        ],
                      ),
                    ),
            ),
            if (!settings.value.pointedOut)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
                child: Text(
                  swappable ? 'Machine taken? Tap Swap. Form shows how.' : 'Form shows how to do it.',
                  style: text.bodySmall!.copyWith(color: c.dim),
                ),
              ),
            if (row.notes.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                child: Text(row.notes, style: text.bodySmall!.copyWith(color: c.dim)),
              ),
            const SizedBox(height: 8),
            const _SetColumns(
              number: SizedBox(),
              last: _Cell('Last time', heading: true),
              today: _Cell('Today', heading: true),
              tick: SizedBox(height: 24),
            ),
            for (final (i, set) in row.sets.indexed) _SetRow(row, i, current: set.id == live.workout!.currentSet),
            Padding(
              padding: const EdgeInsets.only(left: 56),
              child: Align(alignment: Alignment.centerLeft, child: TextAction('Add set', () => live.addSet(row.id))),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _more(BuildContext context) async {
    final exercises = live.workout!.exercises;
    final at = exercises.indexWhere((e) => e.id == row.id);
    final selected = row.sets.indexWhere((s) => s.id == live.workout!.currentSet);
    final number = selected >= 0 ? selected : row.sets.length - 1;
    final removeSet = 'Remove set ${number + 1}';
    final choice = await choose(
      context,
      null,
      [
        for (final (label, show) in [
          ('Move up', at > 0),
          ('Move down', at < exercises.length - 1),
          ('Replace exercise', true),
          (removeSet, number >= 0),
          ('Remove exercise', true),
          ('Cancel', true),
        ])
          if (show) (label, label),
      ],
      danger: {removeSet, 'Remove exercise'},
    );
    if (choice == null || !context.mounted) return;
    switch (choice) {
      case 'Move up':
        await live.move(row.id, -1);
      case 'Move down':
        await live.move(row.id, 1);
      case 'Replace exercise':
        final picked = await pickExercises(context, single: true);
        if (picked.isNotEmpty) await live.replace(row.id, picked.first);
      case 'Remove exercise':
        final done = row.sets.where((s) => s.doneAtMs != null).length;
        if (done > 0 &&
            !await confirm(
              context,
              title: 'Remove ${row.exercise.name}?',
              body: done == 1 ? 'Its 1 done set is lost.' : 'Its $done done sets are lost.',
              action: 'Remove',
              cancel: 'Keep it',
            )) {
          return;
        }
        await live.removeExercise(row.id);
      case 'Cancel':
        break;
      default:
        final set = row.sets[number];
        if (set.doneAtMs != null &&
            !await confirm(
              context,
              title: 'Remove set ${number + 1}?',
              body: 'It is done.',
              action: 'Remove',
              cancel: 'Keep it',
            )) {
          return;
        }
        await live.removeSet(set.id);
    }
  }
}

/// The set table: number, last time, today, done.
class _SetColumns extends StatelessWidget {
  const _SetColumns({required this.number, required this.last, required this.today, required this.tick, this.onTap});
  final Widget number, last, today, tick;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.only(left: 24),
              child: Row(
                children: [
                  SizedBox(width: 32, child: number),
                  Expanded(child: last),
                  Expanded(child: today),
                ],
              ),
            ),
          ),
        ),
        SizedBox(width: 48, child: tick),
      ],
    ),
  );
}

class _Cell extends StatelessWidget {
  const _Cell(this.text, {this.heading = false, this.dim = false});
  final String text;
  final bool heading, dim;

  @override
  Widget build(BuildContext context) {
    final color = context.colors.dim;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(
          text,
          style: heading
              ? Theme.of(context).textTheme.labelMedium!.copyWith(color: color)
              : dim
              ? DefaultTextStyle.of(context).style.copyWith(color: color, fontWeight: FontWeight.w400)
              : null,
        ),
      ),
    );
  }
}

class _SetRow extends StatelessWidget {
  const _SetRow(this.row, this.index, {required this.current});
  final WorkoutExercise row;
  final int index;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final set = row.sets[index];
    final done = set.doneAtMs != null;
    final (mark, kind) = switch (set.setType) {
      SetType.normal => ('${index + 1}', ''),
      SetType.warmUp => ('W', ', warm-up'),
      SetType.drop => ('D', ', drop set'),
      SetType.failure => ('F', ', to failure'),
    };
    void toggle() => done ? live.undo(set.id) : completeSet(context, row.exercise, set);

    final line = ColoredBox(
      color: current ? c.up : Colors.transparent,
      child: DefaultTextStyle.merge(
        style: Theme.of(context).textTheme.bodyLarge!
            .copyWith(fontSize: 18, fontWeight: current ? FontWeight.w700 : FontWeight.w400),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: _SetColumns(
            // Selecting ends a rest, so the set already being rested for is left alone.
            onTap: current && !done ? null : () => live.select(set.id),
            number: SizedBox(
              height: 56,
              child: Align(alignment: Alignment.centerLeft, child: _Cell(mark, dim: true)),
            ),
            last: _Cell(isFirstTime(row) ? 'First time' : describeValues(row.exercise, set.previous), dim: true),
            today: _Cell(describeToday(row.exercise, set.values)),
            tick: Semantics(
              button: true,
              label: 'Set ${index + 1}$kind ${done ? 'done, tap to undo' : 'not done'}',
              excludeSemantics: true,
              onTap: toggle,
              child: InkResponse(
                onTap: toggle,
                child: SizedBox.square(
                  dimension: 48,
                  child: Center(
                    child: SetTick(done: done, current: current),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    // While resting the dock says it, and reads it out.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        line,
        RecordLine(
          row.exercise,
          set,
          padding: const EdgeInsets.fromLTRB(56, 0, 24, 8),
          announce: live.restLeft == null,
        ),
      ],
    );
  }
}
