import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/amount.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/number_pad.dart';
import 'package:material_ui/material_ui.dart';

/// Ticks a set. One still missing a weight it needs asks for the weight instead, and is not ticked:
/// it would be kept without one. Zero can be typed.
Future<void> completeSet(BuildContext context, Exercise exercise, WorkoutSet set) async {
  final blank = needsWeight(exercise) && set.values.weightGrams == null;
  // A step just pressed may not have reached this page yet.
  if (blank && (await live.settledSet(set.id))?.values.weightGrams == null) {
    if (context.mounted) await _typeNumber(context, Amount(exercise, Field.weight), set);
    return;
  }
  await live.complete(set.id);
}

/// Asks for one number of a set on our number pad.
Future<void> _typeNumber(BuildContext context, Amount amount, WorkoutSet set) async {
  final typed = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => NumberPad(amount, amount.of(set.values)),
  );
  final number = typed == null ? null : amount.parse(typed);
  if (number != null) await live.setValues(set.id, (v) => amount.put(v, number));
}

/// The panel at the bottom of the live page: a flat square block.
class DockPanel extends StatelessWidget {
  const DockPanel({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.colors.up,
    child: Padding(padding: const EdgeInsets.fromLTRB(24, 16, 24, 16), child: child),
  );
}

/// The current set: its numbers, steppers and Done.
class SetDock extends StatelessWidget {
  const SetDock(this.exercise, this.index, {super.key});
  final WorkoutExercise exercise;
  final int index;

  bool get _anyBlank => exercise.sets.any((s) => s.values.weightGrams == null);

  @override
  Widget build(BuildContext context) {
    final set = exercise.sets[index];
    final done = set.doneAtMs != null;
    final text = Theme.of(context).textTheme;
    final fields = fieldsFor(exercise.exercise);
    return DockPanel(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Not for a weight the routine already gave.
          if (!done && needsWeight(exercise.exercise) && isFirstTime(exercise) && _anyBlank)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text('Pick a weight you could lift two more times at the end.', style: text.titleSmall),
            ),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 16,
            children: [
              Text('Set ${index + 1} of ${exercise.sets.length}', style: text.titleSmall),
              if (done) Text('Editing a finished set', style: text.bodySmall!.copyWith(color: context.colors.dim)),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              spacing: fields.length > 2 ? 8 : 24,
              children: [for (final field in fields) Expanded(child: _Stepper(Amount(exercise.exercise, field), set))],
            ),
          ),
          // A change is saved as it is made; this button only moves on.
          MainButton(
            done ? 'Save change' : 'Done',
            () => done ? live.stopEditing() : completeSet(context, exercise.exercise, set),
          ),
        ],
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper(this.amount, this.set);
  final Amount amount;
  final WorkoutSet set;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final value = amount.text(amount.of(set.values));

    Widget button(String sign, String label, int by) => Expanded(
      child: MediaQuery.withNoTextScaling(
        child: SideButton(sign, () => _step(by), semanticLabel: '$label ${amount.unit}', large: true),
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          label: '${amount.of(set.values) == null ? 'No' : value} ${amount.unit}, type a number',
          excludeSemantics: true,
          onTap: () => _typeNumber(context, amount, set),
          child: InkWell(
            onTap: () => _typeNumber(context, amount, set),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                // Already very large; growing it further only makes the dock taller.
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.3,
                  child: Builder(
                    builder: (context) => Text.rich(
                      TextSpan(
                        text: value,
                        style: text.displayMedium,
                        children: [
                          TextSpan(
                            text: ' ${amount.unit}',
                            style: text.bodyMedium!.copyWith(
                              color: c.dim,
                              fontStyle: FontStyle.normal,
                              letterSpacing: 0,
                            ),
                          ),
                        ],
                      ),
                      textScaler: MediaQuery.textScalerOf(context),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(spacing: 4, children: [button('−', 'Less', -1), button('+', 'More', 1)]),
      ],
    );
  }

  void _step(int by) => live.setValues(set.id, (v) => amount.put(v, amount.step(amount.of(v), by)));
}
