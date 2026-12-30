import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/shapes.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:material_ui/material_ui.dart';

/// One day of the month. A day with a workout is bold over a slanted red line; today is bold, over an
/// empty one while nothing is done.
class CalendarDay extends StatelessWidget {
  const CalendarDay(this.day, {super.key, required this.now, required this.workouts, this.onTap});
  final DateTime day, now;

  /// Names of the workouts started on this day.
  final List<String> workouts;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final today = day == DateTime(now.year, now.month, now.day);
    final trained = workouts.isNotEmpty;
    final cell = SizedBox(
      height: 48,
      child: Stack(
        alignment: Alignment.center,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '${day.day}',
              style: AppType.text.copyWith(
                color: trained || today ? c.ink : c.dim,
                fontWeight: trained || today ? FontWeight.w700 : null,
              ),
            ),
          ),
          if (trained || today)
            Positioned(
              bottom: 2,
              child: Container(
                width: 20,
                height: 6,
                // Told apart from a day done by its shape, not only by its colour.
                decoration: ShapeDecoration(
                  color: trained ? c.hot : null,
                  shape: SlantBorder(
                    radius: 0,
                    lean: 0.56,
                    side: trained ? BorderSide.none : BorderSide(color: c.ink, width: 1.5),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    return Semantics(
      container: true,
      excludeSemantics: true,
      button: onTap != null,
      onTap: onTap,
      label: [fullDay(day, now), if (today) 'today', trained ? workouts.join(', ') : 'no workout'].join(', '),
      child: onTap == null ? cell : InkWell(onTap: onTap, child: cell),
    );
  }
}
