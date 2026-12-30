/// What a list is narrowed to: a few words in a line, each opening its choices.
library;

import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:material_ui/material_ui.dart';

/// One way to narrow a list. [chosen] is null for "Any".
typedef Filter = ({String name, List<String> options, String? chosen, ValueChanged<String?> choose});

class FilterLine extends StatelessWidget {
  const FilterLine(this.filters, {super.key});
  final List<Filter> filters;

  Future<void> _open(BuildContext context, Filter filter) async {
    FocusScope.of(context).unfocus();
    final value = await choose(context, filter.name, [
      ('Any', ''),
      for (final option in filter.options) (option, option),
    ], current: filter.chosen ?? '');
    if (value != null) filter.choose(value.isEmpty ? null : value);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 24),
    child: Wrap(
      spacing: 28,
      children: [
        for (final filter in filters)
          Semantics(
            button: true,
            label: '${filter.name}, ${filter.chosen?.toLowerCase() ?? 'any'}',
            excludeSemantics: true,
            onTap: () => _open(context, filter),
            child: InkWell(
              onTap: () => _open(context, filter),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    Flexible(
                      child: Text(
                        filter.chosen ?? filter.name,
                        style: AppType.weight(
                          650,
                          16,
                        ).copyWith(color: filter.chosen == null ? context.colors.dim : context.colors.ink),
                      ),
                    ),
                    Glyph(
                      Glyphs.down,
                      size: 16,
                      color: filter.chosen == null ? context.colors.dim : context.colors.ink,
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    ),
  );
}
