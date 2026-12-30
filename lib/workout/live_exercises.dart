import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/library/exercise_picker.dart';
import 'package:fit_app/library/form_choices.dart';
import 'package:fit_app/library/model_view.dart';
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
import 'package:fit_app/workout/countdown.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/set_dock.dart';
import 'package:fit_app/workout/swap_sheet.dart';
import 'package:material_ui/material_ui.dart';

class LiveExercise extends StatelessWidget {
  const LiveExercise(
    this.row, {
    super.key,
    required this.currentKey,
    required this.toggle,
    required this.open,
    required this.mistake,
    required this.demoKey,
    required this.onDemo,
    required this.onMistake,
    required this.onLeave,
  });
  final WorkoutExercise row;
  final GlobalKey? currentKey;
  final void Function(WorkoutExercise, int, Offset? at) toggle;

  /// Whether how to do it is playing here, and which mistake it shows.
  final bool open;
  final String? mistake;

  /// On the demo while it is open, so the page can bring it into view.
  final Key? demoKey;

  /// Opens or closes the demo. [picture] is where the finger was.
  final void Function(BuildContext picture) onDemo;
  final ValueChanged<String?> onMistake;

  /// Before another page covers the workout.
  final VoidCallback onLeave;

  bool get swappable => row.sets.isEmpty || row.sets.any((s) => s.doneAtMs == null);

  @override
  Widget build(BuildContext context) => row.section == Section.workout ? _lifting(context) : _around(context);

  /// The picture, the name and the menu.
  Widget _top(BuildContext context, String under) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final exercise = row.exercise;
    final name = InkWell(
      onTap: currentKey == null ? () => live.open(row) : null,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              exercise.name,
              style: text.titleMedium!.copyWith(fontSize: 19, height: 1.2, fontWeight: FontWeight.w700),
            ),
            if (under.isNotEmpty) Text(under, style: text.bodySmall!.copyWith(color: c.dim)),
          ],
        ),
      ),
    );
    final big = isBigText(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 24, right: 8),
          child: Row(
            children: [
              _picture(context),
              const SizedBox(width: 12),
              if (big) const Spacer() else Expanded(child: name),
              IconButton(
                tooltip: 'More, ${exercise.name}',
                color: c.ink,
                onPressed: () => _more(context),
                icon: const Icon(Icons.more_horiz),
              ),
            ],
          ),
        ),
        if (big) Padding(padding: const EdgeInsets.symmetric(horizontal: 24), child: name),
      ],
    );
  }

  /// One of the warm-up or the stretch: its numbers, a timer for a held time, and Done.
  Widget _around(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final exercise = row.exercise;
    final done = row.sets.where((s) => s.doneAtMs != null).length;
    final all = row.sets.isNotEmpty && done == row.sets.length;
    final open_ = row.sets.indexWhere((s) => s.doneAtMs == null);
    final index = open_ < 0 ? row.sets.length - 1 : open_;
    final set = index < 0 ? null : row.sets[index];
    final current = set != null && set.id == live.workout!.currentSet;
    final under = [
      if (isOneSided(exercise.id)) 'Each side',
      if (row.sets.length > 1) '$done of ${row.sets.length} done',
    ].join(', ');

    Widget cell(Amount amount) {
      final value = amount.of(set!.values);
      final shown = amount.text(value);
      return Semantics(
        button: true,
        label: '${exercise.name}, ${value == null ? 'No' : shown} ${amount.unit}, type a number',
        excludeSemantics: true,
        onTap: () => editNumber(context, row, index, amount.field),
        child: InkWell(
          onTap: () => editNumber(context, row, index, amount.field),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 72),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(color: all ? null : c.up2, borderRadius: BorderRadius.circular(3)),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(shown, style: text.titleMedium!.copyWith(fontSize: 19, fontWeight: FontWeight.w800)),
                  Text(amount.unit, style: text.bodySmall!.copyWith(color: c.dim)),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final time = set?.values.durationS;
    Offset? at;
    return ColoredBox(
      key: current ? currentKey : null,
      color: all
          ? c.hot.withValues(alpha: 0.12)
          : current
          ? c.up
          : Colors.transparent,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.line)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _top(context, under),
              if (open) _Demo(exercise, key: demoKey, mistake: mistake, onMistake: onMistake),
              if (row.notes.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                  child: Text(row.notes, style: text.bodySmall!.copyWith(color: c.dim)),
                ),
              if (set != null) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                  // The button stays on the right, where the ticks are; under the numbers when the words are large.
                  child: Flex(
                    direction: isBigText(context) ? Axis.vertical : Axis.horizontal,
                    crossAxisAlignment: isBigText(context) ? CrossAxisAlignment.start : CrossAxisAlignment.center,
                    spacing: 12,
                    children: [
                      Flexible(
                        flex: isBigText(context) ? 0 : 1,
                        fit: isBigText(context) ? FlexFit.loose : FlexFit.tight,
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [for (final field in fieldsFor(exercise)) cell(Amount(exercise, field))],
                        ),
                      ),
                      all
                          ? Semantics(
                              button: true,
                              label: '${exercise.name} done, tap to undo',
                              excludeSemantics: true,
                              onTap: () => toggle(row, index, null),
                              child: InkWell(
                                onTap: () => toggle(row, index, at),
                                onTapUp: (details) => at = details.globalPosition,
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(minHeight: 48),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    spacing: 8,
                                    children: [
                                      SetTick(done: true, current: false, large: true),
                                      Text('Done', style: TextStyle(fontWeight: FontWeight.w700)),
                                    ],
                                  ),
                                ),
                              ),
                            )
                          : Listener(
                              onPointerUp: (event) => at = event.position,
                              child: SlantButton(
                                'Done',
                                () {
                                  toggle(row, index, at);
                                  at = null;
                                },
                                icon: Icons.check,
                                chosen: current ? true : null,
                                semanticLabel: 'Done, ${exercise.name}',
                              ),
                            ),
                    ],
                  ),
                ),
                if (!all && time != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Countdown(key: ValueKey(set.id), set: set.id, seconds: time, name: exercise.name),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _lifting(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final exercise = row.exercise;
    final first = isFirstTime(row);
    final amounts = [for (final field in fieldsFor(exercise)) Amount(exercise, field)];
    final big = isBigText(context);
    final tip =
        first && needsWeight(exercise) && row.sets.any((s) => s.values.weightGrams == null && s.doneAtMs == null);
    final stacked = big || amounts.length == 3;
    final why = row.stepUp;
    final note = text.bodySmall!.copyWith(color: c.dim);
    Widget padded(Widget child) => Padding(padding: const EdgeInsets.symmetric(horizontal: 24), child: child);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _top(context, muscleName(mainMuscle(exercise))),
            if (open) _Demo(exercise, key: demoKey, mistake: mistake, onMistake: onMistake),
            // Clear of the picture or the open demo above.
            if (why != null || row.notes.isNotEmpty || tip) const SizedBox(height: 16),
            if (why != null) padded(Text(stepUpText(exercise, why), style: text.titleSmall)),
            if (why != null && (row.notes.isNotEmpty || tip)) const SizedBox(height: 8),
            if (row.notes.isNotEmpty) padded(Text(row.notes, style: note)),
            if (row.notes.isNotEmpty && tip) const SizedBox(height: 8),
            if (tip) padded(Text('Pick a weight you could lift two more times at the end.', style: text.titleSmall)),
            const SizedBox(height: 12),
            _columns(context, amounts, stacked, first),
            for (var i = 0; i < row.sets.length; i++) _columns(context, amounts, stacked, first, index: i),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: Wrap(
                children: [
                  SlantButton(
                    'Set',
                    () => live.addSet(row.id),
                    icon: Icons.add,
                    semanticLabel: 'Add set, ${exercise.name}',
                  ),
                  if (swappable) SlantButton('Swap', () => showSwapSheet(context, row), icon: Icons.swap_horiz),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The picture is the button that plays how to do it.
  Widget _picture(BuildContext context) {
    final c = context.colors;
    final exercise = row.exercise;
    final clip = hasClip(exercise.clipId);
    final label = '${open ? 'Close how' : 'How'} to do ${exercise.name}';
    return Builder(
      builder: (picture) {
        void tap() => clip ? onDemo(picture) : openExercise(context, exercise.id);
        return Semantics(
          button: true,
          label: label,
          excludeSemantics: true,
          onTap: tap,
          child: InkWell(
            onTap: tap,
            child: Container(
              width: 96,
              height: 80,
              decoration: BoxDecoration(color: c.up, borderRadius: BorderRadius.circular(3)),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ExerciseImage(
                    pictureId(exercise),
                    key: ValueKey(exercise.id),
                    // Not twice the same movement, one above the other.
                    moving: !open && currentKey != null && live.restLeft == null,
                  ),
                  if (clip)
                    Positioned(
                      left: 4,
                      bottom: 4,
                      child: Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(color: c.ink, borderRadius: BorderRadius.circular(3)),
                        child: Icon(open ? Icons.close : Icons.play_arrow, size: 18, color: c.bg),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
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
    // Narrow phones give the numbers less, so "Last time" keeps its room.
    final narrow = MediaQuery.sizeOf(context).width < 350;
    final gap = narrow ? 4.0 : 8.0;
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
      final numberText = Text(
        label,
        style: Theme.of(context).textTheme.titleMedium!.copyWith(fontSize: 19, fontWeight: FontWeight.w800),
      );
      return control(
        '${here}set $number, ${value == null ? 'No' : label} ${amount.unit}, type a number',
        () => editNumber(context, row, index!, amount.field),
        Container(
          alignment: Alignment.center,
          constraints: const BoxConstraints(minHeight: 44),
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
        child: Padding(
          padding: const EdgeInsets.only(left: 4, right: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (stacked && !large) Padding(padding: const EdgeInsets.only(left: 56), child: last),
              // Beside the numbers every point counts: "Last time" needs the room.
              ConstrainedBox(
                constraints: BoxConstraints(minHeight: set == null ? 28 : 56),
                child: Row(
                  children: [
                    SizedBox(
                      width: 48,
                      child: set == null || current && !done
                          ? heading(mark)
                          : control('${here}select set $number$kind', () => live.select(set.id), Text(mark)),
                    ),
                    const SizedBox(width: 8),
                    if (large) Expanded(child: last) else if (stacked) const Spacer() else Expanded(child: lastInRow),
                    if (!large)
                      for (final (i, amount) in amounts.indexed) ...[
                        SizedBox(width: gap),
                        if (stacked)
                          Expanded(flex: 3, child: cell(amount))
                        else
                          SizedBox(
                            width: i == 0 && amounts.length > 1 ? (narrow ? 60 : 76) : (narrow ? 52 : 64),
                            child: cell(amount),
                          ),
                      ],
                    SizedBox(width: gap),
                    SizedBox(
                      width: 48,
                      child: set == null
                          ? null
                          : _tick(
                              (at) => toggle(row, index!, at),
                              (tap, up) => control(
                                '${here}set $number$kind ${done ? 'done, tap to undo' : 'not done'}',
                                tap,
                                SetTick(done: done, current: current, large: true),
                                up: up,
                              ),
                            ),
                    ),
                  ],
                ),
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
        Widget option(IconData icon, String label, {Widget? detail}) {
          return Ruled(
            line: false,
            onTap: () => Navigator.pop(context, label),
            child: Row(
              spacing: 16,
              children: [
                Icon(icon, color: context.colors.ink),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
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
                option(Icons.play_arrow, 'Exercise details', detail: Text('3D, mistakes and your best', style: dim)),
                // Within its own part.
                if (at > 0 && exercises[at - 1].section == row.section) option(Icons.arrow_upward, 'Move up'),
                if (at < exercises.length - 1 && exercises[at + 1].section == row.section)
                  option(Icons.arrow_downward, 'Move down'),
                option(Icons.sync, 'Replace exercise'),
                if (number >= 0) option(Icons.remove, removeSet),
                option(Icons.delete_outline, 'Remove exercise'),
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
      case 'Exercise details':
        onLeave();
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

/// How to do it, playing where the exercise is: the 3D, and its mistakes to pick from.
class _Demo extends StatelessWidget {
  const _Demo(this.exercise, {super.key, required this.mistake, required this.onMistake});
  final Exercise exercise;
  final String? mistake;
  final ValueChanged<String?> onMistake;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // Room for the download or what went wrong, also in large words.
    final height = MediaQuery.textScalerOf(context).scale(216).clamp(216.0, 300.0);
    return Container(
      color: c.up,
      margin: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: height,
            child: Semantics(
              container: true,
              label: '${exercise.name} in 3D. Drag to turn.',
              // The native view is costly, so there is one only while it can be seen.
              child: OnScreen(
                initially: false,
                builder: (context, onScreen) => onScreen
                    ? ModelView(exercise.clipId!, mistake: mistake, background: c.up)
                    : const SizedBox.expand(),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 8),
            child: ExcludeSemantics(
              child: Text(
                'Drag to turn',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall!.copyWith(color: c.dim),
              ),
            ),
          ),
          FormChoices(exercise, chosen: mistake, onChoose: onMistake),
        ],
      ),
    );
  }
}
