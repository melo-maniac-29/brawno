import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/shapes.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

/// One day as a slanted block.
class DayBlock extends StatelessWidget {
  const DayBlock({super.key, this.width, required this.height, this.color, this.border, this.child});
  final double? width;
  final double height;
  final Color? color, border;
  final Widget? child;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    alignment: Alignment.center,
    decoration: ShapeDecoration(
      color: color,
      shape: SlantBorder(radius: 2, side: border == null ? BorderSide.none : BorderSide(color: border!, width: 2)),
    ),
    child: child,
  );
}

/// Monday to Sunday of a week to choose: a block for each day, filled on training days.
class DayBars extends StatelessWidget {
  const DayBars(this.training, {super.key});
  final List<bool> training;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final style = Theme.of(context).textTheme.labelSmall!.copyWith(fontSize: 12);
    return Semantics(
      label: [
        for (final (i, on) in training.indexed)
          if (on) weekdayNames[i],
      ].join(', '),
      excludeSemantics: true,
      child: Row(
        spacing: 2,
        children: [
          for (final (i, on) in training.indexed)
            Expanded(
              child: Column(
                spacing: 4,
                children: [
                  DayBlock(width: double.infinity, height: 28, color: on ? c.ink : c.up),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(weekdayNames[i][0], style: style.copyWith(color: on ? c.ink : c.dim)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
