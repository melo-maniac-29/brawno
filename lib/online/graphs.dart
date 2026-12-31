/// The three graphs of a profile, drawn from what the service holds, or from the same as this phone
/// works it out. Each is read aloud as one sentence.
library;

import 'dart:math';

import 'package:fit_app/app.dart';
import 'package:fit_app/online/shown.dart';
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
  final YearMarksData year;
  final DateTime now;
  final bool pale;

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

/// "30 to 75 kg" over a line with one point for each month. What went down is drawn as it is.
class LiftGraph extends StatelessWidget {
  const LiftGraph(this.lift, this.exercise, this.now, {super.key});
  final Data lift;
  final Exercise exercise;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final pounds = settings.value.pounds;
    final points = liftPoints(lift);
    final plus = exercise.kind == Kind.bodyweightAdded ? '+' : '';
    String weight(int grams) => '$plus${formatWeight(grams, pounds: pounds)}';
    final since = monthName(DateTime(points.first.month ~/ 12, points.first.month % 12 + 1), now);
    return Semantics(
      container: true,
      label: liftSays(exercise.name, lift, now, pounds: pounds, added: plus.isNotEmpty),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 30, 24, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Lean(
              '${weight(points.first.grams)} to ${weight(points.last.grams)} ${weightUnit(pounds: pounds)}',
              AppType.question.copyWith(fontSize: 34),
            ),
            Text('${exercise.name}, since $since', style: AppType.small.copyWith(color: c.dim)),
            const SizedBox(height: 14),
            // It draws itself once, from the left.
            TweenAnimationBuilder(
              tween: Tween(begin: 0.0, end: 1.0),
              duration: motion(context, 400),
              builder: (context, drawn, _) =>
                  CustomPaint(size: const Size(double.infinity, 72), painter: _Line(points, drawn, c)),
            ),
          ],
        ),
      ),
    );
  }
}

class _Line extends CustomPainter {
  const _Line(this.points, this.drawn, this.colors);
  final List<({int month, int grams})> points;
  final double drawn;
  final AppColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final lowest = points.map((p) => p.grams).reduce(min), highest = points.map((p) => p.grams).reduce(max);
    final months = points.last.month - points.first.month;
    Offset at(({int month, int grams}) p) => Offset(
      6 + (size.width - 12) * (p.month - points.first.month) / max(months, 1),
      highest == lowest
          ? size.height / 2
          : size.height - 6 - (size.height - 12) * (p.grams - lowest) / (highest - lowest),
    );
    final line = Path()..moveTo(at(points.first).dx, at(points.first).dy);
    for (final p in points.skip(1)) {
      line.lineTo(at(p).dx, at(p).dy);
    }
    final shown = Path();
    for (final part in line.computeMetrics()) {
      shown.addPath(part.extractPath(0, part.length * drawn), Offset.zero);
    }
    canvas.drawPath(
      shown,
      Paint()
        ..color = colors.ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round,
    );
    // A small slanted mark where it begins, and a green one where it ends.
    void mark(Offset o, Color colour) {
      const lean = 2.0;
      canvas.drawPath(
        Path()..addPolygon([
          o + const Offset(-4 + lean, -5),
          o + const Offset(4 + lean, -5),
          o + const Offset(4 - lean, 5),
          o + const Offset(-4 - lean, 5),
        ], true),
        Paint()..color = colour,
      );
    }

    mark(at(points.first), colors.ink);
    if (drawn == 1) mark(at(points.last), colors.hot);
  }

  @override
  bool shouldRepaint(_Line old) => old.drawn != drawn || old.points != points || old.colors != colors;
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
            Text('This week', style: AppType.weight(700, 16)),
            weekBars(week, now),
            if (name != null) Text('$name today${done ? ', done' : ''}', style: AppType.text),
          ],
        ),
      ),
    );
  }
}
