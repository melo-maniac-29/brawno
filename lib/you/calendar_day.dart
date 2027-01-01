import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:material_ui/material_ui.dart';

/// One day of the month. A day with a workout is bold with a line under it; today stands on a
/// quiet square.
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
      child: Center(
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(color: today ? c.up : null, borderRadius: BorderRadius.circular(10)),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${day.day}',
                    style: AppType.weight(
                      trained || today ? 700 : 400,
                      15,
                    ).copyWith(color: trained || today ? c.ink : c.dim),
                  ),
                ),
              ),
              // Told apart without colour.
              Container(width: 14, height: 2, color: trained ? c.ink : null),
            ],
          ),
        ),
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
