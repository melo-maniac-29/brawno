import 'dart:math';

import 'package:fit_app/app.dart';
import 'package:fit_app/coach/entries.dart';
import 'package:fit_app/online/account_rows.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/progress/body_weight_page.dart';
import 'package:fit_app/progress/muscles_page.dart';
import 'package:fit_app/progress/series.dart';
import 'package:fit_app/progress/year.dart';
import 'package:fit_app/progress/year_page.dart';
import 'package:fit_app/progress/your_year.dart';
import 'package:fit_app/share/load.dart';
import 'package:fit_app/progress/you_sections.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/scene.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/you/calendar_day.dart';
import 'package:fit_app/you/past_workout_page.dart';
import 'package:fit_app/you/settings_page.dart';
import 'package:fit_app/you/workouts_page.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show Int64List;
import 'package:material_ui/material_ui.dart';

/// Ten years back is as far as a run is counted.
const _runWeeks = 520;

typedef _Data = ({
  /// The latest workout, or null before the first one.
  WorkoutSummary? last,
  int run,

  /// The day of every workout that counts: a star each.
  List<DateTime> days,
  bool stronger,
  List<Lift> lifts,
  DateTime month,
  List<WorkoutSummary> inMonth,
  ThisWeek week,
  BodyWeight? weight,
  YearMarksData? year,
  Review? review,
});

class YouTab extends StatefulWidget {
  const YouTab({super.key, this.now = DateTime.now});

  /// The clock. Tests set it.
  final DateTime Function() now;

  @override
  State<YouTab> createState() => _YouTabState();
}

class _YouTabState extends State<YouTab> {
  /// Null means the current month, also after it rolls over.
  DateTime? _chosen;

  DateTime get _thisMonth => DateTime(widget.now().year, widget.now().month);
  DateTime get _month => _chosen ?? _thisMonth;

  Future<_Data> _load() async {
    final now = widget.now();
    final month = _month;
    final last = (await store.workouts(limit: 1)).firstOrNull;
    final weight = (await latestWeights(rangeStart(3, now))).lastOrNull;
    final week = await loadThisWeek(now);
    if (last == null) {
      return (
        last: null,
        run: 0,
        days: <DateTime>[],
        stronger: false,
        lifts: <Lift>[],
        month: month,
        inMonth: <WorkoutSummary>[],
        week: week,
        weight: weight,
        year: null,
        review: null,
      );
    }
    final monday = weekStart(now);
    // All of them, once. The calendar shows every one; the numbers only those that count.
    final all = await allWorkouts(now);
    final counted = [
      for (final w in all)
        if (w.counts) w,
    ];
    List<WorkoutSummary> of(List<WorkoutSummary> list, DateTime month) => [
      for (final w in list)
        if (dayOf(w.startedMs) case final day when day.year == month.year && day.month == month.month) w,
    ];
    final days = [for (final w in counted) dayOf(w.startedMs)];
    final inMonth = of(all, month);
    final (:stronger, :lifts) = await loadLifts(now);
    return (
      last: last,
      // Built from the date, so a clock change does not shift a week.
      run: await store.weeksInARow(
        weekStartsMs: Int64List.fromList([
          for (var i = 0; i < _runWeeks; i++)
            DateTime(monday.year, monday.month, monday.day - 7 * i).millisecondsSinceEpoch,
        ]),
      ),
      days: days,
      stronger: stronger,
      lifts: lifts,
      month: month,
      inMonth: inMonth,
      week: week,
      weight: weight,
      year: YearMarksData.from(days, now),
      review: yearInReview(days, now),
    );
  }

  void _move(int months) {
    final next = DateTime(_month.year, _month.month + months);
    setState(() => _chosen = next == _thisMonth ? null : next);
  }

  void _open(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  Widget _settings() => QuietAction('Settings', () => _open(const SettingsPage()));

  @override
  Widget build(BuildContext context) => Loader(
    of: _month,
    load: _load,
    header: SafeArea(bottom: false, child: PageTitle('You', action: _settings())),
    builder: (context, data) =>
        // Not a lazy list: it is short, and nothing in it has to load again when scrolled back to.
        UnderStatusBar(
          Skies.night.sky,
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ..._sky(context, data),
                // What I have with others. Without an account, one row at the end.
                const CoachRows(),
                if (data.last == null) ..._nothing(context, data) else ..._training(context, data),
                if (online case final part? when !part.signedIn) const TrainWithOthers(),
              ],
            ),
          ),
        ),
  );

  /// The night of the workouts: the count, the stars in a band that nothing is written on, the
  /// words below them and the hills down to the page.
  List<Widget> _sky(BuildContext context, _Data data) {
    final count = data.days.length;
    final band = max(120.0, MediaQuery.sizeOf(context).height * 0.22);
    final String? since = count == 0
        ? null
        : '${plural(count, 'workout')} since '
              '${monthName(data.days.reduce((a, b) => a.isBefore(b) ? a : b), widget.now())}';
    return [
      Scene(
        Time.night,
        hills: 0,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
              child: Wrap(
                alignment: since == null ? WrapAlignment.end : WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 16,
                children: [
                  if (since != null) Text(since, style: AppType.small),
                  _settings(),
                ],
              ),
            ),
            // Mine first, and what did not work.
            if (online case final part? when part.signedIn) AccountRows(now: widget.now),
          ],
        ),
      ),
      ExcludeSemantics(
        child: Scene(
          Time.night,
          stars: count,
          hills: 0,
          // Before the first one, the place that waits for it.
          child: SizedBox(
            height: band,
            child: count > 0
                ? null
                : Center(
                    child: SizedBox.square(
                      dimension: 28,
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          shape: CircleBorder(side: BorderSide(color: AppColors.dark.hot, width: 2)),
                        ),
                      ),
                    ),
                  ),
          ),
        ),
      ),
      Scene(
        Time.night,
        hills: 80,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 96),
          child: count > 0
              ? Headline('Every star is a day you went.', AppType.question, header: true)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 16,
                  children: [
                    Text('Your first star comes with your first workout.', style: AppType.say),
                    BigButton('Go to my first workout', () => homeTab.value = HomeTab.today.index),
                  ],
                ),
        ),
      ),
    ];
  }

  List<Widget> _nothing(BuildContext context, _Data data) => [
    // The weight can be written down before the first workout.
    _weightRow(data),
    if (online?.signedIn ?? false) const PeopleRow(),
  ];

  List<Widget> _training(BuildContext context, _Data data) {
    final now = widget.now();
    final month = _month;
    final last = data.last!;
    final low = data.week.low;
    final sets = data.week.muscles.fold(0, (sum, m) => sum + m.sets);
    final String muscles;
    if (low != null) {
      final (said, next) = lowText(low, now);
      muscles = [said, ?next].join(' ').replaceFirst(RegExp(r'\.$'), '');
    } else {
      muscles = sets == 0 ? 'Nothing yet since Monday' : '${plural(sets, 'set')} since Monday';
    }
    return [
      if (data.lifts.isNotEmpty) ...[
        SectionTitle(data.stronger ? 'Getting stronger' : 'What you do most'),
        for (final lift in data.lifts)
          LiftRow(lift, key: ValueKey(lift.exercise.id), stronger: data.stronger, now: widget.now),
        const SizedBox(height: 16),
      ],
      ValueRow(
        'All workouts',
        under: 'The last one: ${last.name}, ${relativeDay(dayOf(last.startedMs), now, inText: true)}',
        onTap: () => _open(WorkoutsPage(now: widget.now)),
      ),
      _weightRow(data),
      ValueRow(
        'Muscles this week',
        under: muscles,
        onTap: () => _open(MusclesPage(now: widget.now)),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 8, 0),
        child: Row(
          children: [
            Expanded(
              child: Semantics(header: true, child: Text(monthName(month, now), style: AppType.weight(600, 23))),
            ),
            IconButton(
              tooltip: 'Previous month',
              onPressed: () => _move(-1),
              icon: Glyph(Glyphs.back, color: context.colors.ink),
            ),
            IconButton(
              tooltip: 'Next month',
              onPressed: month.isBefore(_thisMonth) ? () => _move(1) : null,
              icon: Glyph(Glyphs.forward, color: month.isBefore(_thisMonth) ? context.colors.ink : context.colors.dim),
            ),
          ],
        ),
      ),
      if (data.run >= 2)
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Text(
            '${data.run} weeks in a row with a workout',
            style: AppType.small.copyWith(color: context.colors.dim),
          ),
        ),
      // The month on screen may be newer than what is loaded.
      _Calendar(month: month, now: now, workouts: data.month == month ? data.inMonth : const [], open: _openDay),
      const SizedBox(height: 10),
      if (data.review case final review?)
        ValueRow('Your ${review.year}', onTap: () => _open(YourYearPage(review, now: widget.now)), forward: true),
      // The month says which days, the year says how it goes.
      if (data.year case final year?)
        ValueRow(
          year.count > 0 ? 'Your year' : 'Earlier years',
          onTap: () => _open(YearPage(now: widget.now)),
          forward: true,
        ),
      if (online?.signedIn ?? false) const PeopleRow(),
    ];
  }

  Widget _weightRow(_Data data) {
    final weight = data.weight;
    var said = 'Not written down yet';
    if (weight != null) {
      final day = relativeDay(dayOf(weight.atMs), widget.now(), inText: true);
      said = '${weightText(weight.grams)}, ${day == 'today' || day == 'yesterday' ? day : 'on $day'}';
    }
    return ValueRow(
      'Body weight',
      under: said,
      onTap: () => openBodyWeight(context, now: widget.now),
    );
  }

  /// The workout of a day, or which of them where there are more.
  Future<void> _openDay(DateTime day, List<WorkoutSummary> workouts) async {
    var id = workouts.first.id;
    if (workouts.length > 1) {
      final chosen = await chooseOption<int>(
        context,
        title: fullDay(day, widget.now()),
        options: [for (final w in workouts) (w.id, null, w.name, timeOfDayText(w.startedMs))],
      );
      if (chosen == null || !mounted) return;
      id = chosen;
    }
    await openPastWorkout(context, id, now: widget.now);
  }
}

/// The month as a grid.
class _Calendar extends StatelessWidget {
  const _Calendar({required this.month, required this.now, required this.workouts, required this.open});
  final DateTime month, now;
  final List<WorkoutSummary> workouts;
  final void Function(DateTime day, List<WorkoutSummary> workouts) open;

  @override
  Widget build(BuildContext context) {
    final small = AppType.small.copyWith(color: context.colors.dim);
    final byDay = <int, List<WorkoutSummary>>{};
    // Oldest first.
    for (final workout in workouts.reversed) {
      final day = dayOf(workout.startedMs);
      if (day.month == month.month) byDay.putIfAbsent(day.day, () => []).add(workout);
    }

    final cells = <Widget>[
      for (var i = 0; i < leadingBlanks(month); i++) const SizedBox(),
      for (var day = 1; day <= daysIn(month); day++)
        () {
          final date = DateTime(month.year, month.month, day);
          final found = byDay[day] ?? const <WorkoutSummary>[];
          return CalendarDay(
            date,
            now: now,
            workouts: [for (final w in found) w.name],
            onTap: found.isEmpty ? null : () => open(date, found),
          );
        }(),
    ];
    while (cells.length % 7 != 0) {
      cells.add(const SizedBox());
    }

    Widget row(List<Widget> children) => Row(children: [for (final child in children) Expanded(child: child)]);

    return Padding(
      // Seven across a narrow phone need all the width there is.
      padding: EdgeInsets.symmetric(horizontal: MediaQuery.sizeOf(context).width < 360 ? 0 : 12),
      child: Column(
        children: [
          ExcludeSemantics(
            child: row([
              for (final letter in weekdayLetters)
                Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(letter, style: small),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 4),
          for (var i = 0; i < cells.length; i += 7) row(cells.sublist(i, i + 7)),
        ],
      ),
    );
  }
}
