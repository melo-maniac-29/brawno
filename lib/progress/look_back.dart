/// Look back: a week, a month, and the doors to them and to the year. Every line is a fact about
/// what was done; a week or a month with nothing has no page.
library;

import 'package:fit_app/progress/bests_page.dart';
import 'package:fit_app/progress/going.dart';
import 'package:fit_app/progress/history_page.dart';
import 'package:fit_app/progress/muscles_page.dart';
import 'package:fit_app/progress/series.dart';
import 'package:fit_app/progress/year.dart';
import 'package:fit_app/progress/year_page.dart';
import 'package:fit_app/progress/your_year.dart';
import 'package:fit_app/share/card.dart';
import 'package:fit_app/share/load.dart';
import 'package:fit_app/share/share_page.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/you/calendar_day.dart';
import 'package:fit_app/you/past_workout_page.dart';
import 'package:material_ui/material_ui.dart';

/// How many bests are named on a page; the rest are a tap away.
const _named = 4;

typedef _Data = ({
  List<WorkoutSummary> workouts,
  Totals totals,
  int before,
  List<DayBest> bests,
  Map<String, int> parts,
  List<String> stronger,
  List<Exercise> lifts,
});

/// The week that starts on [monday], or the month that starts on [first].
class LookBackPage extends StatelessWidget {
  const LookBackPage.week(DateTime monday, {super.key, this.now = DateTime.now}) : start = monday, month = false;
  const LookBackPage.month(DateTime first, {super.key, this.now = DateTime.now}) : start = first, month = true;
  final DateTime start;
  final bool month;
  final DateTime Function() now;

  DateTime _after(int periods) =>
      month ? DateTime(start.year, start.month + periods) : DateTime(start.year, start.month, start.day + 7 * periods);

  Future<_Data> _load() async {
    final from = start.millisecondsSinceEpoch, to = _after(1).millisecondsSinceEpoch;
    final before = _after(-1).millisecondsSinceEpoch;
    final workouts = [
      for (final w in await store.workoutsBetween(fromMs: from, toMs: to))
        if (w.counts) w,
    ];
    final days = {for (final w in workouts) dayOf(w.startedMs)}.length;
    final earlier = [
      for (final w in await store.workoutsBetween(fromMs: before, toMs: from))
        if (w.counts) w,
    ];
    final stronger = <String>[];
    final lifts = <Exercise>[];
    if (month && days > 0) {
      // The sentence looks back three months, and ends with this one.
      final since = DateTime(start.year, start.month - 2).millisecondsSinceEpoch;
      final over = !now().isBefore(_after(1));
      for (final done in await store.mostDone(fromMs: from, limit: 12)) {
        if (stronger.length == 3) break;
        final points = [
          for (final p in await store.exerciseProgress(id: done.exercise.id, fromMs: since))
            if (p.startedMs < to) p,
        ];
        // What was only done since is no part of this month.
        if (!points.any((p) => p.startedMs >= from)) continue;
        final measure = measuresFor(done.exercise, points).firstOrNull;
        final said = measure == null ? null : thenAndNow(done.exercise, measure, points, now(), ended: over);
        if (said == null || !said.up) continue;
        stronger.add(said.said);
        lifts.add(done.exercise);
      }
    }
    return (
      workouts: workouts,
      totals: await store.totals(fromMs: from, toMs: to),
      before: month ? {for (final w in earlier) dayOf(w.startedMs)}.length : earlier.length,
      bests: await store.bests(fromMs: from, toMs: to),
      parts: byGroup(await store.exerciseSets(fromMs: from, toMs: to), month ? _weeksIn(now()) : 1),
      stronger: stronger,
      lifts: lifts,
    );
  }

  /// The weeks of the month so far, for the average of one; never less than one.
  double _weeksIn(DateTime at) {
    final days = at.isBefore(_after(1)) ? at.day : daysIn(start);
    return days < 7 ? 1 : days / 7;
  }

  String get _title {
    final at = now();
    if (month) return monthName(start, at);
    final end = DateTime(start.year, start.month, start.day + 6);
    return start.month == end.month
        ? '${start.day} to ${end.day} ${monthName(end, at)}'
        : '${start.day} ${monthName(start, at)} to ${end.day} ${monthName(end, at)}';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Loader(
        of: (start, month),
        load: _load,
        header: const PageHead(),
        builder: (context, data) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageHead(
              action: data.workouts.isEmpty
                  ? null
                  : QuietAction(
                      'Share',
                      () => openShare(context, () => month ? _sharedMonth(data) : sharedWeek(start)),
                      says: month ? 'Share my month' : 'Share my week',
                      glyph: Glyphs.share,
                    ),
            ),
            Expanded(child: _body(context, data)),
          ],
        ),
      ),
    ),
  );

  Widget _body(BuildContext context, _Data data) {
    final c = context.colors;
    final at = now();
    final count = data.workouts.length;
    final days = {for (final w in data.workouts) dayOf(w.startedMs)};
    Widget line(String text, [TextStyle? style, double above = 4]) => Padding(
      padding: EdgeInsets.fromLTRB(24, above, 24, 0),
      child: Text(text, style: style ?? AppType.say),
    );
    final head = [
      line('Look back', AppType.say.copyWith(color: c.dim), 12),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 8),
        child: Headline(_title, AppType.question, header: true),
      ),
    ];
    if (count == 0) return ListView(children: [...head, line('No workout in it.')]);
    final minutes = minutesText(Duration(minutes: data.totals.minutes.toInt()));
    final sets = data.totals.sets > 0 ? ' ${plural(data.totals.sets.toInt(), 'set')}.' : '';
    final more = (month ? days.length : count) - data.before;
    final bests = data.bests;
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        ...head,
        // The count is the one loud thing here.
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Figure(
              '$count',
              unit: count == 1 ? 'workout' : 'workouts',
              under: bound('$minutes.$sets'),
              size: 96,
              says: bound('${plural(count, 'workout')}. $minutes.$sets'),
            ),
          ),
        ),
        if (!month) _week(context, data.workouts, at),
        if (month) _month(context, data.workouts, at),
        if (data.stronger.isNotEmpty) ...[
          const SectionTitle('Stronger'),
          for (final (i, said) in data.stronger.indexed)
            ValueRow(
              data.lifts[i].name,
              under: said,
              onTap: () => openExerciseHistory(context, data.lifts[i].id, now: now),
            ),
        ],
        if (bests.isNotEmpty) ...[
          SectionTitle(bests.length == 1 ? '1 new best' : '${bests.length} new bests'),
          for (final best in bests.take(_named)) BestRow(best, now: now),
          if (bests.length > _named)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Align(
                alignment: Alignment.centerLeft,
                child: QuietAction('All your bests', () => openBests(context, now: now)),
              ),
            ),
        ],
        if (data.parts.isNotEmpty) ...[
          const SectionTitle('What you trained'),
          PartRows(data.parts),
          if (month) line('An average week.', AppType.small.copyWith(color: c.dim)),
        ],
        if (month) ...[
          if (usualText(data.workouts) case final usual?) line(usual, AppType.say, 24),
          if (data.before > 0) line('${monthName(_after(-1), at)}: ${plural(data.before, 'day')}.', AppType.text, 12),
        ] else if (data.before > 0 && more >= 0)
          line(more == 0 ? 'The same as the week before.' : '$more more than the week before.', AppType.say, 24),
      ],
    );
  }

  /// The month as a picture: the same card as a year's.
  Future<Shared> _sharedMonth(_Data data) async {
    final weeks = <DateTime, int>{};
    final last = _after(1).subtract(const Duration(days: 1));
    for (var d = weekStart(start); !d.isAfter(last); d = DateTime(d.year, d.month, d.day + 7)) {
      weeks[d] = 0;
    }
    for (final w in data.workouts) {
      final monday = weekStart(dayOf(w.startedMs));
      weeks[monday] = (weeks[monday] ?? 0) + 1;
    }
    final counts = weeks.values.toList();
    return SharedYear(
      title: monthName(start, now()),
      count: data.workouts.length,
      weeksWith: counts.where((n) => n > 0).length,
      weeks: counts,
      current: -1,
    );
  }

  Widget _letters(BuildContext context) => ExcludeSemantics(
    child: Row(
      children: [
        for (final letter in weekdayLetters)
          Expanded(
            child: Center(
              child: FittedBox(
                child: Text(letter, style: AppType.small.copyWith(color: context.colors.dim)),
              ),
            ),
          ),
      ],
    ),
  );

  /// Seven days, each done one marked.
  Widget _week(BuildContext context, List<WorkoutSummary> workouts, DateTime at) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 16, 12, 0),
    child: Column(
      children: [
        _letters(context),
        Row(
          children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: _cell(context, DateTime(start.year, start.month, start.day + i), at, [
                  for (final w in workouts)
                    if (dayOf(w.startedMs) == DateTime(start.year, start.month, start.day + i)) w,
                ]),
              ),
          ],
        ),
      ],
    ),
  );

  Widget _cell(BuildContext context, DateTime date, DateTime at, List<WorkoutSummary> found) => CalendarDay(
    date,
    now: at,
    workouts: [for (final w in found) w.name],
    onTap: found.isEmpty ? null : () => openPastWorkout(context, found.last.id, now: now),
  );

  Widget _month(BuildContext context, List<WorkoutSummary> workouts, DateTime at) {
    final byDay = <int, List<WorkoutSummary>>{};
    // Newest first.
    for (final w in workouts) {
      byDay.putIfAbsent(dayOf(w.startedMs).day, () => []).add(w);
    }
    final cells = <Widget>[
      for (var i = 0; i < leadingBlanks(start); i++) const SizedBox(),
      for (var day = 1; day <= daysIn(start); day++)
        _cell(context, DateTime(start.year, start.month, day), at, byDay[day] ?? const []),
    ];
    while (cells.length % 7 != 0) {
      cells.add(const SizedBox());
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(
        MediaQuery.sizeOf(context).width < 360 ? 0 : 12,
        16,
        MediaQuery.sizeOf(context).width < 360 ? 0 : 12,
        0,
      ),
      child: Column(
        children: [
          _letters(context),
          for (var i = 0; i < cells.length; i += 7)
            Row(children: [for (final cell in cells.sublist(i, i + 7)) Expanded(child: cell)]),
        ],
      ),
    );
  }
}

/// "You mostly go on Monday, Wednesday and Friday, in the evening." From eight workouts, and only
/// the half of it that most of them bear out.
String? usualText(List<WorkoutSummary> workouts) {
  if (workouts.length < 8) return null;
  final starts = [for (final w in workouts) DateTime.fromMillisecondsSinceEpoch(w.startedMs)];
  final on = List.filled(7, 0);
  for (final s in starts) {
    on[s.weekday - 1]++;
  }
  // A day with a fifth of them or more, and together most of them.
  final days = [
    for (var i = 0; i < 7; i++)
      if (on[i] * 5 >= starts.length) i,
  ]..sort((a, b) => on[b] - on[a]);
  final top = days.take(3).toList()..sort();
  final covered = top.fold(0, (n, i) => n + on[i]);
  final names = covered * 5 >= starts.length * 3 ? [for (final i in top) weekdayNames[i]] : <String>[];
  final times = {'in the morning': 0, 'in the afternoon': 0, 'in the evening': 0};
  for (final s in starts) {
    final time = s.hour < 12 ? 'in the morning' : (s.hour < 17 ? 'in the afternoon' : 'in the evening');
    times[time] = times[time]! + 1;
  }
  final time = times.entries.where((t) => t.value * 5 >= starts.length * 3).firstOrNull?.key;
  if (names.isEmpty && time == null) return null;
  final list = names.length < 2 ? names.join() : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
  return 'You mostly go${names.isEmpty ? '' : ' on $list'}'
      '${names.isNotEmpty && time != null ? ',' : ''}${time == null ? '' : ' $time'}.';
}

Future<void> openWeek(BuildContext context, DateTime monday, {DateTime Function() now = DateTime.now}) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => LookBackPage.week(monday, now: now)));

Future<void> openLookBack(BuildContext context, {DateTime Function() now = DateTime.now}) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => LookBackDoors(now: now)));

/// The latest week, month and year with a workout in them.
typedef _Doors = ({DateTime? last, Review? year});

class LookBackDoors extends StatelessWidget {
  const LookBackDoors({super.key, this.now = DateTime.now});
  final DateTime Function() now;

  Future<_Doors> _load() async {
    final days = await trainedDays(now());
    final last = days.isEmpty ? null : days.first;
    final review = yearInReview(days, now());
    return (last: last, year: review);
  }

  @override
  Widget build(BuildContext context) => SubPage(
    top: const PageHead(),
    child: Loader(
      load: _load,
      builder: (context, doors) {
        final last = doors.last;
        final at = now();
        void open(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
        return ListView(
          children: [
            const PageTitle('Look back'),
            if (last == null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text('Your first week shows here after your first workout.', style: AppType.say),
              )
            else ...[
              ValueRow(
                'Your week',
                under: _weekName(weekStart(last), at),
                forward: true,
                onTap: () => open(LookBackPage.week(weekStart(last), now: now)),
              ),
              ValueRow(
                'Your month',
                under: monthName(last, at),
                forward: true,
                onTap: () => open(LookBackPage.month(DateTime(last.year, last.month), now: now)),
              ),
              ValueRow(
                'The last 52 weeks',
                under: 'Every workout, and earlier years',
                forward: true,
                onTap: () => open(YearPage(now: now)),
              ),
              if (doors.year case final review?)
                ValueRow(
                  'Your year',
                  under: '${review.year}',
                  forward: true,
                  onTap: () => open(YourYearPage(review, now: now)),
                ),
            ],
          ],
        );
      },
    ),
  );

  static String _weekName(DateTime monday, DateTime now) {
    final ago = daysBetween(monday.millisecondsSinceEpoch, weekStart(now).millisecondsSinceEpoch);
    return switch (ago) {
      0 => 'This week',
      7 => 'Last week',
      _ => 'Week of ${monday.day} ${monthName(monday, now)}',
    };
  }
}

/// The one line of Today: on a Monday the week before, on the first of a month the month before.
/// Null on other days, and where there was nothing.
Future<({String said, Widget page})?> lastPeriod(DateTime now, {DateTime Function()? clock}) async {
  final month = now.day == 1;
  if (!month && now.weekday != DateTime.monday) return null;
  final start = month ? DateTime(now.year, now.month - 1) : mondayBack(now, 1);
  final end = month ? DateTime(now.year, now.month) : weekStart(now);
  final from = start.millisecondsSinceEpoch, to = end.millisecondsSinceEpoch;
  final workouts = (await store.totals(fromMs: from, toMs: to)).workouts.toInt();
  if (workouts == 0) return null;
  final bests = (await store.bests(fromMs: from, toMs: to)).length;
  final at = clock ?? () => now;
  return (
    said:
        'Last ${month ? 'month' : 'week'}: ${plural(workouts, 'workout')}'
        '${bests == 0 ? '' : ', $bests new ${bests == 1 ? 'best' : 'bests'}'}.',
    page: month ? LookBackPage.month(start, now: at) : LookBackPage.week(start, now: at),
  );
}
