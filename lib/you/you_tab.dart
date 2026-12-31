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
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

/// Ten years back is as far as a run is counted.
const _runWeeks = 520;

typedef _Data = ({
  /// The latest workout, or null before the first one.
  WorkoutSummary? last,
  int run,
  int thisMonth,
  bool stronger,
  List<Lift> lifts,
  DateTime month,
  List<WorkoutSummary> inMonth,
  ThisWeek week,
  BodyWeight? weight,
  YearMarksData? year,
  Review? review,
});

/// The number rises once a day.
DateTime? _rose;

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
  late final bool _rises;

  DateTime get _thisMonth => DateTime(widget.now().year, widget.now().month);
  DateTime get _month => _chosen ?? _thisMonth;

  @override
  void initState() {
    super.initState();
    final now = widget.now();
    final today = DateTime(now.year, now.month, now.day);
    _rises = _rose != today;
    _rose = today;
  }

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
        thisMonth: 0,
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
    final current = _thisMonth;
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
      thisMonth: of(counted, current).length,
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

  Widget _title() => PageTitle('You', action: QuietAction('Settings', () => _open(const SettingsPage())));

  @override
  Widget build(BuildContext context) => Loader(
    of: _month,
    load: _load,
    header: SafeArea(bottom: false, child: _title()),
    builder: (context, data) {
      // Read as it stands: the title, the number, then Settings.
      Widget read(double order, Widget child) => Semantics(sortKey: OrdinalSortKey(order), child: child);
      final number = _number(context, data);
      final top = Theme(
        data: AppTheme.dark,
        child: Builder(
          // Material, so that plain words take the night's pale ink also on a light phone.
          builder: (context) => Material(
            type: MaterialType.transparency,
            child: Scene(
              Time.night,
              stars: data.year?.count ?? 0,
              child: Semantics(
                container: true,
                explicitChildNodes: true,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 72),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                        child: Row(
                          spacing: 16,
                          children: [
                            Expanded(child: read(0, Headline('You', AppType.question, header: true))),
                            read(2, QuietAction('Settings', () => _open(const SettingsPage()))),
                          ],
                        ),
                      ),
                      // Mine first, and what did not work.
                      if (online case final part? when part.signedIn) read(0.5, AccountRows(now: widget.now)),
                      if (number != null) read(1, number),
                      // A new person's night has no stars yet, and says so.
                      if (data.last == null) read(1.5, _nothingYet()),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      // Not a lazy list: it is short, and nothing in it has to load again when scrolled back to.
      return UnderStatusBar(
        Skies.night.sky,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              top,
              // What I have with others. Without an account, one row at the end.
              const CoachRows(),
              if (data.last == null) ..._nothing(context, data) else ..._training(context, data),
              if (online case final part? when !part.signedIn) const TrainWithOthers(),
            ],
          ),
        ),
      );
    },
  );

  /// The weeks in a row, or with fewer than two the workouts of this month; never a zero.
  Widget? _number(BuildContext context, _Data data) {
    if (data.last == null) return null;
    final (count, words) = data.run >= 2
        ? (data.run, 'weeks in a row with a workout')
        : (data.thisMonth, 'workout${data.thisMonth == 1 ? '' : 's'} this month');
    if (count == 0) return null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
      child: Semantics(
        container: true,
        label: '$count $words',
        excludeSemantics: true,
        child: Rise(
          duration: _rises ? motion(context, 280) : Duration.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              Headline('$count', AppType.word),
              Text(words, style: AppType.say),
            ],
          ),
        ),
      ),
    );
  }

  Widget _nothingYet() => Padding(
    padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        Headline('Nothing yet', AppType.day),
        Text('Your first star comes with your first workout.', style: AppType.say),
        // The place waiting for it.
        ExcludeSemantics(
          child: Align(
            alignment: Alignment(0.6, 0),
            child: SizedBox.square(
              dimension: 22,
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  shape: CircleBorder(side: BorderSide(color: AppColors.dark.hot, width: 2)),
                ),
              ),
            ),
          ),
        ),
        BigButton('Go to my first workout', () => homeTab.value = HomeTab.today.index),
      ],
    ),
  );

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
      ],
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 8, 0),
        child: Row(
          children: [
            Expanded(
              child: Semantics(header: true, child: Text(monthName(month, now), style: AppType.weight(600, 16))),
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
      // The month on screen may be newer than what is loaded.
      _Calendar(month: month, now: now, workouts: data.month == month ? data.inMonth : const [], open: _openDay),
      const SizedBox(height: 10),
      if (data.review case final review?)
        ValueRow(
          'Your ${review.year}',
          under: plural(review.count, 'workout'),
          onTap: () => _open(YourYearPage(review, now: widget.now)),
          forward: true,
        ),
      // The month says which days, the year says how it goes.
      if (data.year case final year?)
        if (year.count > 0)
          YearBlock(year, onTap: () => _open(YearPage(now: widget.now)))
        else
          ValueRow('Earlier years', onTap: () => _open(YearPage(now: widget.now)), forward: true),
      ValueRow(
        'All workouts',
        under: 'The last one: ${last.name}, ${relativeDay(dayOf(last.startedMs), now, inText: true)}',
        onTap: () => _open(WorkoutsPage(now: widget.now)),
      ),
      ValueRow(
        'Muscles this week',
        under: muscles,
        onTap: () => _open(MusclesPage(now: widget.now)),
      ),
      _weightRow(data),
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
