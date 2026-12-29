import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/shapes.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

/// The seven days of this week: ticked when done, filled when a workout is planned.
class WeekStrip extends StatelessWidget {
  const WeekStrip(this.days, {super.key, required this.names, required this.selected, this.onTap});
  final List<DayPlan> days;

  /// What is planned on each day, or null for rest.
  final List<String?> names;
  final int selected;

  /// Null when the days are only to be looked at.
  final ValueChanged<int>? onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
    child: Row(children: [for (final (i, day) in days.indexed) Expanded(child: _day(context, i, day))]),
  );

  Widget _day(BuildContext context, int i, DayPlan day) {
    final c = context.colors;
    final on = i == selected;
    final done = day.doneWorkout != null;
    final name = names[i];
    final style = Theme.of(context).textTheme.labelSmall!;
    final ahead = !done && !day.madeUp && name != null;
    final says = [weekdayNames[i], name ?? 'rest', if (done) 'done' else if (day.madeUp) 'made up'].join(', ');
    // Seven share the width: larger text than this would run into the next day.
    return Semantics(
      button: onTap != null,
      selected: on,
      label: says,
      excludeSemantics: true,
      onTap: onTap == null ? null : () => onTap!(i),
      child: InkWell(
        onTap: onTap == null ? null : () => onTap!(i),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 68),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    weekdayNames[i].substring(0, 3),
                    textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
                    style: on ? style.copyWith(fontWeight: FontWeight.w700) : style.copyWith(color: c.dim),
                  ),
                ),
              ),
              DayBlock(
                width: 34,
                height: 24,
                color: done ? c.hot : (ahead ? c.planned : null),
                border: on
                    ? c.ink
                    : done || day.madeUp
                    ? c.hot
                    : (ahead ? c.planned : c.up2),
                child: done || day.madeUp ? Icon(Icons.check, size: 16, color: done ? Colors.white : c.hot) : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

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
