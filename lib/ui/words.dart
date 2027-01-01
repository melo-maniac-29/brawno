import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:material_ui/material_ui.dart';

/// A few choices as words in a row that wraps. The one chosen is filled.
class ChosenWords<T> extends StatelessWidget {
  const ChosenWords(this.options, this.chosen, this.onChoose, {super.key});
  final Map<T, String> options;
  final T chosen;
  final ValueChanged<T> onChoose;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget word(T value, String label) {
      final on = value == chosen;
      return Semantics(
        container: true,
        button: true,
        selected: on,
        inMutuallyExclusiveGroup: true,
        label: label,
        excludeSemantics: true,
        onTap: () => onChoose(value),
        child: InkWell(
          onTap: () => onChoose(value),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Center(
              widthFactor: 1,
              child: Container(
                constraints: const BoxConstraints(minHeight: 40, minWidth: 48),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(color: on ? c.ink : c.up, borderRadius: BorderRadius.circular(10)),
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: AppType.weight(on ? 600 : 500, 15).copyWith(color: on ? c.bg : c.ink),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Wrap(spacing: 8, children: [for (final MapEntry(:key, :value) in options.entries) word(key, value)]),
    );
  }
}
