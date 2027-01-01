/// A few words to choose one of: the chosen one is in ink with a line under it. A name for the
/// same look as on the exercises page, for these pages.
library;

import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:material_ui/material_ui.dart';

class UnderWords<T> extends StatelessWidget {
  const UnderWords(this.options, this.chosen, this.onChoose, {super.key});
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
                padding: const EdgeInsets.only(top: 4, bottom: 4),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: on ? c.ink : c.bg, width: 2)),
                ),
                child: Text(label, style: AppType.weight(on ? 600 : 400, 15).copyWith(color: on ? c.ink : c.dim)),
              ),
            ),
          ),
        ),
      );
    }

    return Wrap(spacing: 16, children: [for (final MapEntry(:key, :value) in options.entries) word(key, value)]);
  }
}
