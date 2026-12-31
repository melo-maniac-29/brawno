import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:material_ui/material_ui.dart';

/// One day of the month. A day with a workout is bold in a filled circle; today is bold, in a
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
          // A day done is a filled circle and today a ring: told apart without the colours.
          if (trained || today)
            Container(
              width: 40,
              height: 40,
              decoration: ShapeDecoration(
                color: trained ? c.hot : null,
                shape: CircleBorder(side: today ? BorderSide(color: c.ink, width: 2) : BorderSide.none),
              ),
            ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '${day.day}',
              style: AppType.text.copyWith(
                color: trained ? c.onHot : (today ? c.ink : c.dim),
                fontWeight: trained || today ? FontWeight.w600 : null,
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
