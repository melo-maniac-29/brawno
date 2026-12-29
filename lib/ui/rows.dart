/// The rows of the week, the plans and their exercises.
library;

import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// A picture of the movement, or its room when there is none.
Widget rowPicture(String? id, {double width = 64, double height = 60}) => ExcludeSemantics(
  child: SizedBox(width: width, height: height, child: id == null ? null : ExerciseImage(id)),
);

/// A day or a workout on a line: what comes before, its name and what it holds, a picture and a mark.
class DayRow extends StatelessWidget {
  const DayRow({
    super.key,
    this.day,
    required this.name,
    this.under,
    this.picture,
    this.pictureFirst = false,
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
  final String? picture;
  final bool pictureFirst;
  final IconData? trailing;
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
    final style = text.headlineMedium!.copyWith(fontSize: 22, height: 1.1, color: off ? c.dim : null);
    final words = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (big && day != null) Text(day!, style: text.bodyMedium!.copyWith(color: c.dim)),
        Text(name, style: style),
        if (under != null) Text(under!, style: text.bodySmall!.copyWith(color: c.dim)),
      ],
    );
    final image = picture == null || big ? null : rowPicture(picture);
    final row = Container(
      constraints: BoxConstraints(minHeight: compact ? 56 : 80),
      padding: const EdgeInsets.fromLTRB(24, 8, 16, 8),
      decoration: BoxDecoration(
        color: lifted ? c.up : null,
        border: line ? Border(bottom: BorderSide(color: c.line)) : null,
      ),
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
          if (pictureFirst && !big) rowPicture(picture),
          Expanded(child: words),
          if (!pictureFirst) ?image,
          if (trailing != null) Icon(trailing, color: c.dim, size: 22),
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

/// A picture of a movement with its name and a line about it.
class PictureRow extends StatelessWidget {
  const PictureRow({
    super.key,
    required this.picture,
    required this.name,
    required this.under,
    this.trailing,
    this.below,
    this.onTap,
    this.line = true,
    this.faded = false,
  });
  final String picture, name, under;

  /// At the end of the row, and under the words.
  final Widget? trailing, below;
  final VoidCallback? onTap;
  final bool line;

  /// The picture of what was not done.
  final bool faded;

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
            Opacity(opacity: faded ? 0.35 : 1, child: rowPicture(picture)),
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
