/// The three graphs of a profile, drawn from what the service holds, or from the same as this phone
/// works it out. Each is read aloud as one sentence.
library;

import 'package:fit_app/app.dart';
import 'package:fit_app/online/shown.dart';
import 'package:fit_app/progress/graph.dart';
import 'package:fit_app/progress/series.dart' show Measure, groundStep;
import 'package:fit_app/progress/year.dart';
import 'package:fit_app/progress/year_marks.dart';
import 'package:fit_app/progress/year_page.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' show Exercise, Kind;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:material_ui/material_ui.dart';

/// The number of workouts, since when, and one mark for each. [pale] while nobody else sees it.
class YearGraph extends StatelessWidget {
  const YearGraph(this.year, this.now, {super.key, this.pale = false});
  final bool pale;
  final YearMarksData year;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      container: true,
      label: year.spoken,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 26, 24, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Counted(year.count, number: 96, word: 34),
            Text(year.since(now), style: AppType.small.copyWith(color: c.dim)),
            const SizedBox(height: 14),
            // Only the marks: faded words cannot be read.
            Opacity(
              opacity: pale ? 0.45 : 1,
              child: YearMarks(year.weeks, current: year.thisWeek, height: 88),
            ),
            const SizedBox(height: 4),
            MarkLabels(year, marksHeight: 88),
          ],
        ),
      ),
    );
  }
}

/// A profile's one lift: a sentence over its hill, one point for each month.
class LiftGraph extends StatelessWidget {
  const LiftGraph(this.lift, this.exercise, this.now, {super.key});
  final Data lift;
  final Exercise exercise;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final pounds = settings.value.pounds;
    final months = liftPoints(lift);
    final points = [for (final p in months) (ms: _month(p.month), value: p.grams)];
    final plus = exercise.kind == Kind.bodyweightAdded ? '+' : '';
    String weight(int grams) => '$plus${formatWeight(grams, pounds: pounds)}';
    final since = monthName(DateTime.fromMillisecondsSinceEpoch(points.first.ms), now);
    final first = points.first.value, latest = points.last.value;
    // What is less now is not compared.
    final best = points.reduce((a, b) => b.value > a.value ? b : a);
    final more = weight(latest) != weight(first) && latest > first;
    final said = more
        ? '${weight(first)} to ${weight(latest)} ${weightUnit(pounds: pounds)}'
        : 'Best: ${weight(best.value)} ${weightUnit(pounds: pounds)}';
    return Semantics(
      container: true,
      label: more
          ? liftSays(exercise.name, lift, now, pounds: pounds, added: plus.isNotEmpty)
          : '${exercise.name}, best ${weight(best.value)} ${pounds ? 'pounds' : 'kilograms'} '
                'in ${monthName(DateTime.fromMillisecondsSinceEpoch(best.ms), now)}.',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 30, 24, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Headline(said, AppType.question.copyWith(fontSize: 34)),
            Text('${exercise.name}, since $since', style: AppType.small.copyWith(color: c.dim)),
            const SizedBox(height: 14),
            // It grows once, from the ground.
            TweenAnimationBuilder(
              tween: Tween(begin: 0.0, end: 1.0),
              duration: motion(context, 400),
              builder: (context, drawn, _) => CustomPaint(
                size: const Size(double.infinity, 100),
                // A month apart is no break; two months without one is.
                painter: HillPainter(points, c, step: groundStep(Measure.weight), part: drawn, rest: 45),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The instant of a month counted from year 0, its middle.
  static int _month(int month) => DateTime(month ~/ 12, month % 12 + 1, 15).millisecondsSinceEpoch;
}

/// A bar for each day of [week] that has a workout.
DayBars weekBars(Data week, DateTime now) => DayBars([
  for (final (i, day) in (week['days'] as List).indexed)
    if (day != null) (day: weekdayNames[i], done: ((day as Map)['done'] as int) > 0, today: i == now.weekday - 1),
], onTap: null);

/// This week: the bars of its days, and today's workout in words.
class WeekGraph extends StatelessWidget {
  const WeekGraph(this.week, this.now, {super.key});
  final Data week;
  final DateTime now;

  /// Whether a day of it has anything.
  static bool has(Data week) => (week['days'] as List).any((d) => d != null);

  @override
  Widget build(BuildContext context) {
    final days = week['days'] as List;
    final today = now.weekday - 1;
    final name = (days[today] as Map?)?['name'] as String?;
    final done = (((days[today] as Map?)?['done'] as int?) ?? 0) > 0;
    return Semantics(
      container: true,
      label: weekSays(week, now),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 26, 24, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 4,
          children: [
            Text('This week', style: AppType.weight(600, 16)),
            weekBars(week, now),
            if (name != null) Text('$name today${done ? ', done' : ''}', style: AppType.text),
          ],
        ),
      ),
    );
  }
}
