/// The rows of the week, the plans and their exercises.
///
/// [PictureRow] is a row with a face or picture, [DayRow] a day of a week or plan, [NameRow] a name. A hairline
/// divides them.
library;

import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/type.dart';
import 'package:material_ui/material_ui.dart';

/// A day or a workout on a line: what comes before, its name and what it holds, and a mark.
class DayRow extends StatelessWidget {
  const DayRow({
    super.key,
    this.day,
    required this.name,
    this.under,
    this.trailing,
    this.onTap,
    this.lifted = false,
    this.off = false,
    this.compact = false,
    this.line = true,
  });

  /// "Mon", before the name.
  final String? day;
  final String name;
  final String? under;
  final Glyphs? trailing;
  final VoidCallback? onTap;

  /// Today.
  final bool lifted;

  /// A rest day, written smaller and dimmed.
  final bool off;

  /// A lower row, for a rest day in a week that is only being looked at.
  final bool compact;
  final bool line;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final big = isBigText(context);
    final style = AppType.list.copyWith(color: off ? c.dim : null);
    final words = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (big && day != null) Text(day!, style: text.bodyMedium!.copyWith(color: c.dim)),
        Text(name, style: style),
        if (under != null) Text(under!, style: text.bodySmall!.copyWith(color: c.dim)),
      ],
    );
    final row = Container(
      constraints: BoxConstraints(minHeight: compact ? 48 : 64),
      padding: const EdgeInsets.fromLTRB(24, 8, 16, 8),
      decoration: BoxDecoration(color: lifted ? c.up : null),
      child: Row(
        spacing: 12,
        children: [
          if (day != null && !big)
            SizedBox(
              width: 44,
              child: FittedBox(
                alignment: Alignment.centerLeft,
                fit: BoxFit.scaleDown,
                child: Text(day!, style: TextStyle(color: lifted ? c.ink : c.dim)),
              ),
            ),
          Expanded(child: words),
          if (trailing != null) Glyph(trailing!, color: c.dim, size: 16),
        ],
      ),
    );
    if (onTap == null) return MergeSemantics(child: row);
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(onTap: onTap, child: row),
      ),
    );
  }
}

/// An exercise: its name and a line about it.
class NameRow extends StatelessWidget {
  const NameRow({
    super.key,
    required this.name,
    required this.under,
    this.trailing,
    this.below,
    this.onTap,
    this.line = true,
  });
  final String name, under;

  /// At the end of the row, and under the words.
  final Widget? trailing, below;
  final VoidCallback? onTap;
  final bool line;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Ruled(
        line: line,
        minHeight: 76,
        onTap: onTap,
        child: Row(
          spacing: 16,
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: text.titleSmall),
                  Text(under, style: text.bodySmall!.copyWith(color: context.colors.dim)),
                  ?below,
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

/// A row with a round picture: a name with one grey line, and at the right a value or the way on. At
/// least 64 high; with large words the value goes below.
class PictureRow extends StatelessWidget {
  const PictureRow(this.name, {super.key, this.picture, this.under, this.value, this.onTap, this.forward = false});
  final String name;
  final Widget? picture;
  final String? under, value;
  final VoidCallback? onTap;
  final bool forward;

  /// Across the round picture.
  static const round = 44.0;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final big = isBigText(context);
    final end = value == null ? null : Text(value!, style: AppType.list);
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(name, style: AppType.list),
        if (under != null) Text(under!, style: AppType.small.copyWith(color: c.dim)),
        if (big && end != null) end,
      ],
    );
    return MergeSemantics(
      child: Semantics(
        button: onTap != null,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 64, minWidth: double.infinity),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.line)),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                spacing: 16,
                children: [
                  if (picture != null && !big)
                    ClipOval(
                      child: ColoredBox(
                        color: c.up,
                        child: SizedBox.square(
                          dimension: round,
                          child: ExcludeSemantics(child: picture),
                        ),
                      ),
                    ),
                  Expanded(child: words),
                  if (!big) ?end,
                  if (forward) Glyph(Glyphs.forward, size: 16, color: c.dim),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
