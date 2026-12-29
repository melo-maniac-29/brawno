import 'package:fit_app/app.dart';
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
import 'package:fit_app/workout/amount.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/set_dock.dart';
import 'package:fit_app/workout/swap_sheet.dart';
import 'package:material_ui/material_ui.dart';

class LiveExercise extends StatelessWidget {
  const LiveExercise(this.row, {super.key, required this.currentKey, required this.toggle});
  final WorkoutExercise row;
  final GlobalKey? currentKey;
  final void Function(WorkoutExercise, int, Offset? at) toggle;

  bool get swappable => row.sets.isEmpty || row.sets.any((s) => s.doneAtMs == null);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final exercise = row.exercise;
    final first = isFirstTime(row);
    final amounts = [for (final field in fieldsFor(exercise)) Amount(exercise, field)];
    final stacked = isBigText(context) || amounts.length == 3;
    final name = InkWell(
      onTap: currentKey == null ? () => live.open(row) : null,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(exercise.name, style: text.titleMedium),
        ),
      ),
    );
    final how = TextAction('How to do it', () => openExercise(context, exercise.id), icon: Icons.play_arrow);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (isBigText(context)) name,
            Row(
              spacing: 8,
              children: [
                Semantics(
                  button: true,
                  label: 'See good form for ${exercise.name}',
                  child: InkWell(
                    onTap: () => openExercise(context, exercise.id),
                    child: SizedBox.square(
                      dimension: 72,
                      child: ExerciseImage(
                        pictureId(exercise),
                        key: ValueKey(exercise.id),
                        moving: currentKey != null && live.restLeft == null,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [if (!isBigText(context)) name, how],
                  ),
                ),
                IconButton(
                  tooltip: 'More, ${exercise.name}',
                  onPressed: () => _more(context),
                  icon: const Icon(Icons.more_horiz),
                ),
              ],
            ),
            if (!settings.value.pointedOut && currentKey != null)
              Text(
                'Machine taken? Tap Swap. For a demo, tap How to do it.',
                style: text.bodySmall!.copyWith(color: c.dim),
              ),
            if (row.notes.isNotEmpty) Text(row.notes, style: text.bodySmall!.copyWith(color: c.dim)),
            if (first &&
                needsWeight(exercise) &&
                row.sets.any((s) => s.values.weightGrams == null && s.doneAtMs == null))
              Text('Pick a weight you could lift two more times at the end.', style: text.titleSmall),
            const SizedBox(height: 8),
            _columns(context, amounts, stacked, first),
            for (var i = 0; i < row.sets.length; i++) _columns(context, amounts, stacked, first, index: i),
            const SizedBox(height: 8),
            Wrap(
              spacing: 24,
              children: [
                TextAction('Add set', () => live.addSet(row.id), icon: Icons.add),
                if (swappable) TextAction('Swap', () => showSwapSheet(context, row), icon: Icons.swap_horiz),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _columns(BuildContext context, List<Amount> amounts, bool stacked, bool first, {int? index}) {
    final c = context.colors;
    final set = index == null ? null : row.sets[index];
    final done = set?.doneAtMs != null;
    final current = set != null && set.id == live.workout!.currentSet;
    final (mark, kind) = switch (set?.setType) {
      null => ('Set', ''),
      SetType.normal => ('${index! + 1}', ''),
      SetType.warmUp => ('W', ', warm-up'),
      SetType.drop => ('D', ', drop set'),
      SetType.failure => ('F', ', to failure'),
    };
    final number = (index ?? 0) + 1;
    // Every exercise has the same numbers, so a screen reader is told which one.
    final here = '${row.exercise.name}, ';
    Widget heading(String label) => FittedBox(fit: BoxFit.scaleDown, child: Text(label));
    final last = Text(
      set == null
          ? 'Last time'
          : first
          ? 'First time'
          : describeValues(row.exercise, set.previous),
      style: Theme.of(context).textTheme.bodySmall!.copyWith(color: c.dim),
    );
    final record = set == null ? null : recordText(row.exercise, set);
    final large = isBigText(context);
    // Kept in one piece beside the numbers; only an unusually long one is drawn smaller.
    final lastInRow = large ? last : FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: last);
    Widget control(String label, VoidCallback tap, Widget child, {GestureTapUpCallback? up}) => Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: tap,
      child: InkWell(
        onTap: tap,
        onTapUp: up,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Center(child: child),
        ),
      ),
    );
    Widget cell(Amount amount) {
      if (set == null) {
        return heading(switch (amount.field) {
          Field.reps => 'Reps',
          Field.duration => 'Time',
          _ => amount.unit,
        });
      }
      final value = amount.of(set.values);
      final label = amount.text(value);
      final numberText = Text(label, style: Theme.of(context).textTheme.titleMedium);
      return control(
        '${here}set $number, ${value == null ? 'No' : label} ${amount.unit}, type a number',
        () => editNumber(context, row, index!, amount.field),
        Container(
          alignment: Alignment.center,
          constraints: const BoxConstraints(minHeight: 40),
          decoration: BoxDecoration(color: done ? null : c.up2, borderRadius: BorderRadius.circular(3)),
          child: large
              ? Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [numberText, Text(amount.unit)],
                )
              : FittedBox(fit: BoxFit.scaleDown, child: numberText),
        ),
      );
    }

    return ColoredBox(
      key: current ? currentKey : null,
      color: done
          ? c.hot.withValues(alpha: 0.12)
          : current
          ? c.up
          : Colors.transparent,
      child: DefaultTextStyle(
        style: Theme.of(context).textTheme.labelMedium!.copyWith(color: set == null ? c.dim : c.ink),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (stacked && !large) last,
            // Beside the numbers every point counts: "Last time" needs the room.
            Row(
              spacing: large ? 8 : 0,
              children: [
                SizedBox(
                  width: 48,
                  child: set == null || current && !done
                      ? heading(mark)
                      : control('${here}select set $number$kind', () => live.select(set.id), Text(mark)),
                ),
                if (large) Expanded(child: last) else if (!stacked) Expanded(flex: 4, child: lastInRow),
                if (!large)
                  for (final (i, amount) in amounts.indexed) ...[
                    if (i > 0 || !stacked) const SizedBox(width: 4),
                    Expanded(flex: 3, child: cell(amount)),
                  ],
                SizedBox(
                  width: 48,
                  child: set == null
                      ? heading('Done')
                      : _tick(
                          (at) => toggle(row, index!, at),
                          (tap, up) => control(
                            '${here}set $number$kind ${done ? 'done, tap to undo' : 'not done'}',
                            tap,
                            SetTick(done: done, current: current),
                            up: up,
                          ),
                        ),
                ),
              ],
            ),
            if (large && set != null)
              for (final amount in amounts) Padding(padding: const EdgeInsets.only(bottom: 8), child: cell(amount)),
            if (record != null)
              Semantics(
                liveRegion: true,
                container: true,
                child: Text(
                  'Set $number: ${record[0].toLowerCase()}${record.substring(1)}',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
            if (current && live.editing == set.id)
              Wrap(
                spacing: 8,
                children: [const Text('Editing a finished set'), TextAction('Save change', live.stopEditing)],
              ),
          ],
        ),
      ),
    );
  }

  /// Tells [toggle] where a finger tapped. A screen reader and a keyboard tap nowhere.
  Widget _tick(void Function(Offset? at) toggle, Widget Function(VoidCallback, GestureTapUpCallback) build) {
    Offset? at;
    return build(() {
      toggle(at);
      at = null;
    }, (details) => at = details.globalPosition);
  }

  Future<void> _more(BuildContext context) async {
    final exercises = live.workout!.exercises;
    final at = exercises.indexWhere((e) => e.id == row.id);
    final selected = row.sets.indexWhere((s) => s.id == live.workout!.currentSet);
    final number = selected >= 0 ? selected : row.sets.length - 1;
    final removeSet = 'Remove set ${number + 1}';
    final here = exercises.map((e) => e.exercise.id).toSet();
    final alternatives = swappable ? exercisesById(row.alternatives.where((id) => !here.contains(id))) : null;
    final choice = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) {
        final dim = Theme.of(context).textTheme.bodySmall!.copyWith(color: context.colors.dim);
        Widget option(IconData icon, String label, {Widget? detail, bool danger = false}) {
          final color = danger ? context.colors.hotText : context.colors.ink;
          return Ruled(
            line: false,
            onTap: () => Navigator.pop(context, label),
            child: Row(
              spacing: 16,
              children: [
                Icon(icon, color: color),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: TextStyle(color: color, fontWeight: FontWeight.w700),
                      ),
                      ?detail,
                    ],
                  ),
                ),
              ],
            ),
          );
        }

        return SafeArea(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionTitle(row.exercise.name),
                if (swappable)
                  option(
                    Icons.swap_horiz,
                    'Swap, machine is busy',
                    detail: FutureBuilder(
                      future: alternatives,
                      builder: (context, snapshot) {
                        final names = snapshot.data?.values.map((e) => e.name).join(', ') ?? '';
                        return Text(names.isEmpty ? 'Choose another exercise for today' : names, style: dim);
                      },
                    ),
                  ),
                option(Icons.play_arrow, 'How to do it', detail: Text('3D and common mistakes', style: dim)),
                if (at > 0) option(Icons.arrow_upward, 'Move up'),
                if (at < exercises.length - 1) option(Icons.arrow_downward, 'Move down'),
                option(Icons.sync, 'Replace exercise'),
                if (number >= 0) option(Icons.remove, removeSet, danger: true),
                option(Icons.delete_outline, 'Remove exercise', danger: true),
                option(Icons.close, 'Cancel'),
              ],
            ),
          ),
        );
      },
    );
    if (choice == null || !context.mounted) return;
    switch (choice) {
      case 'Swap, machine is busy':
        await showSwapSheet(context, row);
      case 'How to do it':
        await openExercise(context, row.exercise.id);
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
