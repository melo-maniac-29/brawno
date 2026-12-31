import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:material_ui/material_ui.dart';

/// One finished workout in a list: its name, the day and how long it took.
class WorkoutRow extends StatelessWidget {
  const WorkoutRow(this.summary, {super.key, required this.now, required this.onTap, this.underMonth = false});
  final WorkoutSummary summary;
  final DateTime now;
  final VoidCallback onTap;

  /// Under the name of its month, so the day alone says enough.
  final bool underMonth;

  @override
  Widget build(BuildContext context) {
    final day = dayOf(summary.startedMs);
    final said = relativeDay(day, now);
    return ValueRow(
      summary.name,
      under: underMonth && said == fullDay(day, now) ? '${weekdayNames[day.weekday - 1]} ${day.day}' : said,
      value: timeBetween(summary.startedMs, summary.endedMs),
      onTap: onTap,
      forward: true,
    );
  }
}
