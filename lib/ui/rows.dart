/// The rows of the week, the plans and their exercises.
library;

import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// The top of a tab: its title, and at most one action beside it.
class TabTop extends StatelessWidget {
  const TabTop(this.title, {super.key, this.action, this.back = false});
  final String title;
  final Widget? action;

  /// A page over the tabs has the way back before its title.
  final bool back;

  @override
  Widget build(BuildContext context) {
    final words = Semantics(header: true, child: Text(title, style: Theme.of(context).textTheme.headlineMedium));
    return Padding(
      padding: EdgeInsets.fromLTRB(back ? 8 : 24, 8, 12, 0),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56, minWidth: double.infinity),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            if (back)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const BackArrow(),
                  Flexible(child: words),
                ],
              )
            else
              words,
            ?action,
          ],
        ),
      ),
    );
  }
}

class BackArrow extends StatelessWidget {
  const BackArrow({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Back',
    icon: const Icon(Icons.chevron_left, size: 28),
    onPressed: () => Navigator.maybePop(context),
  );
}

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

/// One exercise of a workout: its picture, name and sets.
class ExerciseRow extends StatelessWidget {
  const ExerciseRow({super.key, required this.picture, required this.name, required this.under, required this.onTap});
  final String picture, name, under;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Ruled(
        line: false,
        minHeight: 76,
        onTap: onTap,
        child: Row(
          spacing: 16,
          children: [
            rowPicture(picture),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: text.titleSmall),
                  Text(under, style: text.bodySmall!.copyWith(color: c.dim)),
                ],
              ),
            ),
            Icon(Icons.play_arrow_outlined, color: c.dim),
          ],
        ),
      ),
    );
  }
}
