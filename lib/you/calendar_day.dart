import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/you/dates.dart';
import 'package:material_ui/material_ui.dart';

/// One day of the month. A trained day is filled and shows [letter]; today is outlined.
class CalendarDay extends StatelessWidget {
  const CalendarDay(this.day, {super.key, required this.now, required this.workouts, this.letter});
  final DateTime day, now;

  /// Names of the workouts started on this day.
  final List<String> workouts;
  final String? letter;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme.bodySmall!;
    final today = day == DateTime(now.year, now.month, now.day);
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: [
        fullDay(day, now),
        if (today) 'today',
        workouts.isEmpty ? 'no workout' : 'trained: ${workouts.join(', ')}',
      ].join(', '),
      child: Container(
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: letter == null ? null : c.ink,
          borderRadius: BorderRadius.circular(8),
          border: today ? Border.all(color: c.hot, width: 2) : null,
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            letter ?? '${day.day}',
            style: letter != null
                ? text.copyWith(color: c.bg, fontWeight: FontWeight.w700)
                : text.copyWith(color: today ? c.ink : c.dim),
          ),
        ),
      ),
    );
  }
}
