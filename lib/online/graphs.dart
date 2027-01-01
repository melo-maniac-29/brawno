/// The three graphs of a profile, drawn from what the service holds, or from the same as this phone
/// works it out, each in its [ProfilePart]. Each is read aloud as one sentence.
library;

import 'dart:math';

import 'package:fit_app/app.dart';
import 'package:fit_app/online/shown.dart';
import 'package:fit_app/progress/graph.dart';
import 'package:fit_app/progress/year.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' show Exercise, Kind;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:material_ui/material_ui.dart';

/// A part of a profile: a hairline, its name and, at the right, [who] sees it; then [children].
class ProfilePart extends StatelessWidget {
  const ProfilePart(this.title, {super.key, this.who, required this.children});
  final String title;
  final Widget? who;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final big = isBigText(context);
    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 23, 24, 0),
          child: Semantics(header: true, child: Text(title, style: AppType.part)),
        ),
        if (big && who != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Align(alignment: Alignment.centerLeft, child: who),
          ),
        ...children,
        const SizedBox(height: 24),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(padding: EdgeInsets.symmetric(horizontal: 24), child: Divider()),
        // Beside the name without moving what is under it.
        big || who == null
            ? column
            : Stack(
                children: [
                  column,
                  Positioned(top: 12, right: 24, child: who!),
                ],
              ),
      ],
    );
  }
}

Widget _read(String label, Widget child) => Semantics(
  container: true,
  label: label,
  excludeSemantics: true,
  child: Padding(padding: const EdgeInsets.symmetric(horizontal: 24), child: child),
);

const _bars = 52, _barsHigh = 26.0;

/// The number of workouts in a sentence, and a bar for each of the last 52 weeks.
class YearGraph extends StatelessWidget {
  const YearGraph(this.year, this.now, {super.key});
  final YearMarksData year;
  final DateTime now;

  /// "96 workouts in 52 weeks", or where all of them are in this week or the last, which one that is.
  String get says {
    final count = year.count;
    // Where the last column is not this week, it is last week.
    final ago = year.current - year.weeks.lastIndexWhere((n) => n > 0) + (year.thisWeek < 0 ? 1 : 0);
    return ago < 2 && year.weeks.where((n) => n > 0).length == 1
        ? '${plural(count, 'workout')} so far, all ${ago == 0 ? 'this' : 'last'} week'
        : '${plural(count, 'workout')} in ${plural(year.current + 1, 'week')}';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final seen = year.weeks.sublist(0, year.current + 1);
    return _read(
      year.spoken,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 8),
          // The count large, with what it counts on its line.
          () {
            final words = says.split(' ');
            return Align(
              alignment: Alignment.centerLeft,
              child: Figure(words.first, unit: words[1], under: words.skip(2).join(' '), size: 96),
            );
          }(),
          const SizedBox(height: 16),
          CustomPaint(
            size: const Size(double.infinity, _barsHigh),
            painter: _Bars([...List.filled(max(0, _bars - seen.length), 0), ...seen], c),
          ),
        ],
      ),
    );
  }
}

/// A week without a workout is a short grey line, never a gap.
class _Bars extends CustomPainter {
  _Bars(this.weeks, this.colors);
  final List<int> weeks;
  final AppColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final step = size.width / weeks.length;
    final wide = step * 0.62;
    final unit = min(8.0, size.height / max(1, weeks.reduce(max)));
    final ink = Paint()..color = colors.ink, none = Paint()..color = colors.planned;
    for (final (i, n) in weeks.indexed) {
      // The last one ends on the margin.
      final left = i * step + step - wide;
      final high = n == 0 ? 1.5 : n * unit;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left, size.height - high, wide, high),
          Radius.circular(n == 0 ? 0 : min(1.5, wide / 2)),
        ),
        n == 0 ? none : (i == weeks.length - 1 ? (Paint()..color = colors.hot) : ink),
      );
    }
  }

  @override
  bool shouldRepaint(_Bars old) => old.weeks != weeks || old.colors != colors;
}

/// A profile's one lift: its name, what it was and is, and a line through the months.
class LiftGraph extends StatelessWidget {
  const LiftGraph(this.lift, this.exercise, this.now, {super.key, this.mine = false});
  final Data lift;
  final Exercise exercise;
  final DateTime now;

  /// One's own: the latest point is orange.
  final bool mine;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final pounds = settings.value.pounds;
    final months = liftPoints(lift);
    final points = [for (final p in months) (ms: _month(p.month), value: p.grams)];
    final plus = exercise.kind == Kind.bodyweightAdded ? '+' : '';
    // A number never parts from its unit.
    String weight(int grams) => '$plus${formatWeight(grams, pounds: pounds)}\u00a0${weightUnit(pounds: pounds)}';
    // All within a year, so a month's name says which: no year.
    String month(int m) => monthName(DateTime(m ~/ 12, m % 12 + 1), DateTime(m ~/ 12, m % 12 + 1));
    final first = months.first, last = months.last;
    // What is less now is not compared.
    final best = months.reduce((a, b) => b.grams > a.grams ? b : a);
    final more = weight(last.grams) != weight(first.grams) && last.grams > first.grams;
    final current = last.month == now.year * 12 + now.month - 1;
    final said = more
        ? '${weight(first.grams)} in ${month(first.month)},\n'
              '${weight(last.grams)} ${current ? 'now' : 'in ${month(last.month)}'}'
        : 'Best: ${weight(best.grams)},\nin ${month(best.month)}';
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(exercise.name, style: AppType.small.copyWith(color: c.dim)),
        const SizedBox(height: 10),
        Text(said, style: AppType.list),
      ],
    );
    // It grows once, from the ground.
    Widget line(Size size) => TweenAnimationBuilder(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: motion(context, 400),
      builder: (context, drawn, _) => CustomPaint(
        size: size,
        painter: HillPainter(
          points,
          c,
          // No rounding: the line goes from the foot to the top.
          step: 1,
          part: drawn,
          hill: false,
          latest: mine ? c.mark : null,
        ),
      ),
    );
    return _read(
      more
          ? liftSays(exercise.name, lift, now, pounds: pounds, added: plus.isNotEmpty)
          : '${exercise.name}, best ${formatWeight(best.grams, pounds: pounds)} ${pounds ? 'pounds' : 'kilograms'} '
                'in ${month(best.month)}.',
      isBigText(context)
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [words, line(const Size(double.infinity, 56))],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              spacing: 16,
              children: [
                Expanded(child: words),
                line(const Size(148, 56)),
              ],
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

/// This week: its days, and today's workout in words.
class WeekGraph extends StatelessWidget {
  const WeekGraph(this.week, this.now, {super.key, this.next});
  final Data week;
  final DateTime now;

  /// The first workout of the week after, as "Monday: Push", where this one has none left.
  final String? next;

  /// Whether a day of it has anything.
  static bool has(Data week) => (week['days'] as List).any((d) => d != null);

  /// "Today: Legs, done." or, on a day without one, "Rest today. Friday: Legs."
  String get _words {
    final days = week['days'] as List;
    final today = now.weekday - 1;
    if (days[today] case final Map<dynamic, dynamic> day) {
      return 'Today: ${day['name']}${(day['done'] as int) > 0 ? ', done' : ''}.';
    }
    final later = days.indexWhere((d) => d != null, today + 1);
    final coming = later < 0 ? next : '${weekdayNames[later]}: ${(days[later] as Map)['name']}';
    return coming == null ? 'Rest today.' : 'Rest today. $coming.';
  }

  @override
  Widget build(BuildContext context) => _read(
    weekSays(week, now),
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 9),
        DayBars(weekBars(week, now).days, from: weekStart(now), onTap: null),
        const SizedBox(height: 12),
        Text(_words, style: AppType.small.copyWith(color: context.colors.dim)),
      ],
    ),
  );
}
