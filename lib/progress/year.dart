/// The numbers of your year, one mark for each workout. No screen here, only counting.
library;

import 'dart:math' as math;

import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/format.dart';

/// Whole weeks from the week of [from] to the week of [to]. Counted in UTC, where every day has 24 hours.
int _weeks(DateTime from, DateTime to) {
  final a = weekStart(from), b = weekStart(to);
  return DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays ~/ 7;
}

/// The last weeks, up to a year: one column for each, as many marks as there were workouts.
class YearMarksData {
  const YearMarksData._(this.weeks, this.current, this.start, {this.over = false, this.end = 'Now'});

  /// The weeks of a profile, the last of them this week only where [running], else last week.
  static YearMarksData seen(List<int> counts, DateTime monday, {required bool running}) {
    final columns = counts.length <= 12
        ? 12
        : counts.length <= 26
        ? 26
        : 52;
    final back = counts.length - (running ? 1 : 0);
    return YearMarksData._(
      [...counts, for (var i = counts.length; i < columns; i++) 0],
      counts.length - 1,
      DateTime(monday.year, monday.month, monday.day - 7 * back),
      over: !running,
      end: running ? 'Now' : 'Last week',
    );
  }

  /// Null with no workout in them. [days] are the days of all workouts that count.
  static YearMarksData? from(List<DateTime> days, DateTime now) {
    final ago = [
      for (final day in days)
        if (_weeks(day, now) case final weeks when weeks >= 0) weeks,
    ];
    if (ago.isEmpty) return null;
    final span = ago.reduce(math.max) + 1;
    final columns = span <= 12
        ? 12
        : span <= 26
        ? 26
        : 52;
    final shown = math.min(span, 52);
    final monday = weekStart(now);
    final weeks = List.filled(columns, 0);
    for (final back in ago) {
      if (back < shown) weeks[shown - 1 - back]++;
    }
    final start = DateTime(monday.year, monday.month, monday.day - 7 * (shown - 1));
    return YearMarksData._(weeks, shown - 1, start);
  }

  /// One calendar year, January first: what "Your 2026" looks back on.
  static YearMarksData year(List<DateTime> days, int year, DateTime now) {
    final end = DateTime(year, 12, 31);
    final weeks = List.filled(_weeks(DateTime(year), end) + 1, 0);
    for (final day in days) {
      if (day.year == year) weeks[_weeks(DateTime(year), day)]++;
    }
    final over = now.year > year;
    return YearMarksData._(
      weeks,
      _weeks(DateTime(year), over ? end : now),
      weekStart(DateTime(year)),
      over: over,
      end: over ? null : 'Now',
    );
  }

  /// Workouts of each column; those after [current] are still to come.
  final List<int> weeks;

  /// The column of this week, or the last one of a year that is over.
  final int current;

  /// A calendar year that has ended: none of its weeks is this one.
  final bool over;

  /// What stands under the column [current], if anything: "Now", or "Last week" where this week is
  /// not there.
  final String? end;

  /// The column to mark as this week, or -1 for none.
  int get thisWeek => over ? -1 : current;

  /// The Monday of the first column.
  final DateTime start;

  int get count => weeks.fold(0, (sum, n) => sum + n);
  int get max => weeks.reduce((a, b) => a > b ? a : b);

  /// Weeks without a workout. This one is still running and does not count.
  int get without => weeks.take(end == 'Last week' ? current + 1 : current).where((n) => n == 0).length;

  /// The line under the number.
  String since(DateTime now) => switch (current) {
    0 => 'this week. The first of many.',
    1 => 'since last week',
    51 => 'in the last 52 weeks',
    _ => 'since ${monthName(start, now)}',
  };

  /// The whole picture in one sentence, for a screen reader.
  String get spoken =>
      '${plural(count, 'workout')} in ${plural(current + 1, 'week')}. At most $max in one week.'
      '${without == 0 ? '' : ' ${plural(without, 'week')} without one.'}';

  /// What stands under the marks, each at a column. With [few], the first month and "Now".
  List<(int, String)> labels({bool few = false}) {
    if (weeks.length < 52) return [(current, end ?? 'Now')];
    final found = <(int, String)>[];
    const names = {1: 'January', 4: 'April', 7: 'July', 10: 'October'};
    for (var i = 0; i <= current; i++) {
      // The month whose 1st is in this week, or in whose first week the marks begin.
      final day = DateTime(start.year, start.month, start.day + 7 * i + (i == 0 ? 0 : 6));
      if (day.day <= 7 && names[day.month] != null) found.add((i, names[day.month]!));
    }
    // "Now" needs its room, and "Last week" more of it.
    found.removeWhere((l) => l.$1 > current - (end == 'Last week' ? 9 : 5));
    return [...few ? found.take(1) : found, if (end case final end?) (current, end)];
  }
}

/// A past calendar year, by weeks that start on Monday.
typedef PastYear = ({int year, int count, List<int> weeks});

/// The years before this one that have a workout, the latest first.
List<PastYear> pastYears(List<DateTime> days, DateTime now) {
  final years = <int, List<int>>{};
  for (final day in days) {
    if (day.year >= now.year) continue;
    final weeks = years.putIfAbsent(day.year, () => List.filled(54, 0));
    weeks[_weeks(DateTime(day.year), day)]++;
  }
  return [
    for (final year in years.keys.toList()..sort((a, b) => b - a))
      (year: year, count: years[year]!.fold(0, (sum, n) => sum + n), weeks: _trimmed(years[year]!)),
  ];
}

/// 53 columns, or 54 in the rare year that needs them.
List<int> _trimmed(List<int> weeks) => weeks.last == 0 ? weeks.sublist(0, 53) : weeks;

/// The year looked back on: its number of workouts and of weeks with one, and its days.
typedef Review = ({int year, int count, int weeksWith, List<DateTime> days});

/// From 27 December to 15 January, from four workouts of that year on; otherwise null.
Review? yearInReview(List<DateTime> days, DateTime now) {
  final int year;
  if (now.month == 12 && now.day >= 27) {
    year = now.year;
  } else if (now.month == 1 && now.day <= 15) {
    year = now.year - 1;
  } else {
    return null;
  }
  final of = [
    for (final day in days)
      if (day.year == year) day,
  ];
  if (of.length < 4) return null;
  return (year: year, count: of.length, weeksWith: {for (final day in of) weekStart(day)}.length, days: of);
}
