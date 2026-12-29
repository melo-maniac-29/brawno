import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/shapes.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

/// One day of the month. A trained day is bold over a small red stripe; today is
/// a slanted block of ink.
class CalendarDay extends StatelessWidget {
  const CalendarDay(this.day, {super.key, required this.now, required this.workouts});
  final DateTime day, now;

  /// Names of the workouts started on this day.
  final List<String> workouts;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme.bodyLarge!;
    final today = day == DateTime(now.year, now.month, now.day);
    final trained = workouts.isNotEmpty;
    final inset = isBigText(context) ? 0.0 : 8.0;
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: [
        fullDay(day, now),
        if (today) 'today',
        trained ? 'trained: ${workouts.join(', ')}' : 'no workout',
      ].join(', '),
      child: SizedBox(
        height: 48,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (today)
              Positioned.fill(
                top: 8,
                bottom: 8,
                // Large digits need the whole cell.
                left: inset,
                right: inset,
                child: DecoratedBox(
                  decoration: ShapeDecoration(color: c.ink, shape: const SlantBorder(radius: 2)),
                ),
              ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: today ? inset + 4 : 0),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '${day.day}',
                  style: text.copyWith(
                    color: today ? c.bg : (trained ? c.ink : c.dim),
                    fontWeight: today || trained ? FontWeight.w700 : null,
                  ),
                ),
              ),
            ),
            if (trained)
              Positioned(
                bottom: 0,
                child: Container(
                  width: 20,
                  height: 4,
                  decoration: ShapeDecoration(color: c.hot, shape: const SlantBorder(radius: 0, lean: 0.56)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
