import 'dart:async';

import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/amount.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/number_pad.dart';
import 'package:material_ui/material_ui.dart';

/// Swallows taps for a moment after appearing, so the second tap of a double
/// tap does not press whatever took the place of the first button.
class Settle extends StatefulWidget {
  const Settle({super.key, required this.child});
  final Widget child;

  static const time = Duration(milliseconds: 350);

  @override
  State<Settle> createState() => _SettleState();
}

class _SettleState extends State<Settle> {
  late final Timer _timer = Timer(Settle.time, () => setState(() {}));

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AbsorbPointer(absorbing: _timer.isActive, child: widget.child);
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
          MainButton(done ? 'Save change' : 'Done', () => done ? live.stopEditing() : live.complete(set.id)),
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
          label: '$value ${amount.unit}, type a number',
          excludeSemantics: true,
          onTap: () => _type(context),
          child: InkWell(
            onTap: () => _type(context),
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

  Future<void> _type(BuildContext context) async {
    final typed = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => NumberPad(amount, amount.of(set.values)),
    );
    final number = typed == null ? null : amount.parse(typed);
    if (number != null) await live.setValues(set.id, (v) => amount.put(v, number));
  }
}
