import 'package:fit_app/online/newer.dart';
import 'package:fit_app/online/platform.dart';
import 'package:fit_app/online/site.dart';
import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/library/how.dart';
import 'package:fit_app/workout/open_workout.dart';
import 'package:fit_app/workout/routine_draft.dart';
import 'package:fit_app/online/account_rows.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/backup/backup.dart';
import 'package:fit_app/backup/backup_page.dart';
import 'package:fit_app/progress/bests_page.dart';
import 'package:fit_app/progress/body_weight_page.dart';
import 'package:fit_app/backup/drive.dart';
import 'package:fit_app/progress/going.dart';
import 'package:fit_app/progress/look_back.dart';
import 'package:fit_app/progress/muscles_page.dart';
import 'package:fit_app/progress/series.dart';
import 'package:fit_app/progress/year.dart';
import 'package:fit_app/progress/your_year.dart';
import 'package:fit_app/progress/you_sections.dart';
import 'package:fit_app/share/load.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/week/week.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/you/calendar_day.dart';
import 'package:fit_app/you/past_workout_page.dart';
import 'package:fit_app/you/settings_page.dart';
import 'package:fit_app/you/workouts_page.dart';
import 'package:material_ui/material_ui.dart';

typedef _Data = ({
  /// The latest workout, or null before the first one.
  WorkoutSummary? last,

  /// The day of the first one that counts.
  DateTime? since,
  bool stronger,
  List<Lift> lifts,
  DateTime month,
  List<WorkoutSummary> inMonth,

  /// Bests since the first of this month.
  int bests,
  BodyWeight? weight,
  Review? review,

  /// No copy of the workouts anywhere but here.
  bool noBackup,

  /// Before the first workout: the one the plan has first, and the exercises it is made of.
  Routine? first,
  Map<String, Exercise> known,
});

/// Whether nothing was ever backed up. Quiet where that cannot be looked up.
Future<bool> _noBackup() async {
  final drive = driveBackup;
  if (drive != null && (drive.on || drive.lastMs != null)) return false;
  try {
    return await lastShared() == null;
  } on Object catch (e) {
    debugPrint('Not looked up: $e');
    return false;
  }
}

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
    if (last == null) {
      final week = await viewOverview(now);
      final routines = await loadRoutines();
      final todays = now.weekday - 1;
      return (
        first: routines.byId[week.days[todays].routineId] ?? nextWorkout(week, routines.byId, todays)?.routine,
        known: routines.exercises,
        last: null,
        since: null,
        stronger: false,
        lifts: <Lift>[],
        month: month,
        inMonth: <WorkoutSummary>[],
        bests: 0,
        weight: weight,
        review: null,
        noBackup: false,
      );
    }
    // All of them, once. The calendar shows every one; the numbers only those that count.
    final all = await allWorkouts(now);
    final days = [
      for (final w in all)
        if (w.counts) dayOf(w.startedMs),
    ];
    final (:stronger, :lifts) = await loadLifts(now);
    return (
      last: last,
      since: days.isEmpty ? null : days.reduce((a, b) => a.isBefore(b) ? a : b),
      stronger: stronger,
      lifts: lifts,
      month: month,
      inMonth: [
        for (final w in all)
          if (dayOf(w.startedMs) case final day when day.year == month.year && day.month == month.month) w,
      ],
      bests: (await store.bests(
        fromMs: _thisMonth.millisecondsSinceEpoch,
        toMs: DateTime(now.year, now.month + 1).millisecondsSinceEpoch,
      )).length,
      weight: weight,
      review: yearInReview(days, now),
      noBackup: await _noBackup(),
      first: null,
      known: const <String, Exercise>{},
    );
  }

  void _move(int months) {
    final next = DateTime(_month.year, _month.month + months);
    setState(() => _chosen = next == _thisMonth ? null : next);
  }

  void _open(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  Widget _settings() => QuietAction('Settings', () => _open(const SettingsPage()), glyph: Glyphs.settings);

  @override
  Widget build(BuildContext context) => Loader(
    of: _month,
    load: _load,
    header: SafeArea(bottom: false, child: PageTitle('You', action: _settings())),
    builder: (context, data) {
      // Not a lazy list: it is short, and nothing in it has to load again when scrolled back to.
      final page = SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _top(),
              const _Newer(),
              if (data.last == null) ..._nothing(data) else ..._training(context, data),
            ],
          ),
        ),
      );
      if (data.last != null) return page;
      // Before the first workout there is one thing to do: start it.
      final first = data.first;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: page),
          pageFoot(
            first == null
                ? BigButton('Go to my first workout', () => homeTab.value = HomeTab.today.index)
                : BigButton('Start ${first.name}', () => openWorkout(context, routineId: first.id)),
          ),
        ],
      );
    },
  );

  /// Me and my profile, what did not work, and the way to the settings.
  Widget _top() {
    if (online case final part? when part.signedIn) return AccountRows(now: widget.now, action: _settings());
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
      child: Align(alignment: Alignment.centerRight, child: _settings()),
    );
  }

  List<Widget> _nothing(_Data data) => [
    Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
      child: Text('Your first workout starts the count.', style: AppType.say),
    ),
    // What is true already: the days of this week's plan, and what its first workout holds.
    _PlanWeek(now: widget.now),
    if (data.first case final first?) ...[
      _Title(first.name, action: const SizedBox.shrink()),
      const SizedBox(height: 8),
      for (final entry in first.exercises)
        if (data.known[entry.exerciseId] case final exercise? when entry.section == Section.workout)
          ValueRow(
            listName(exercise),
            under: workSummary(exercise, entry),
            forward: true,
            onTap: () => openExercise(context, exercise.id),
          ),
    ],
    // The weight can be written down before the first workout.
    _weightRow(data),
  ];

  List<Widget> _training(BuildContext context, _Data data) {
    final now = widget.now();
    final month = _month;
    final last = data.last!;
    // Too few points say nothing as a line.
    final noLine = data.lifts.isNotEmpty && data.lifts.every((l) => !LiftRow.draws(l));
    return [
      GoingPart(now: widget.now, since: data.since),
      if (data.lifts.isNotEmpty) ...[
        const _Rule(),
        _Title(
          data.stronger ? 'Getting stronger' : 'Your lifts',
          action: QuietAction(
            'All',
            () => _open(LiftsPage(now: widget.now)),
            says: 'All your exercises',
            glyph: Glyphs.forward,
          ),
        ),
        for (final (i, lift) in data.lifts.indexed)
          LiftRow(lift, key: ValueKey(lift.exercise.id), now: widget.now, line: i > 0),
        if (noLine)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
            child: Text(
              'After a few more workouts, each lift gets a line here that shows where it is going.',
              style: AppType.small.copyWith(color: context.colors.dim),
            ),
          ),
      ],
      BodyPartsPart(now: widget.now),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 8, 0),
        child: Row(
          children: [
            Expanded(
              child: Semantics(header: true, child: Text(monthName(month, now), style: AppType.part)),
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
      const SizedBox(height: 16),
      ValueRow(
        'All workouts',
        under: 'The last one: ${last.name}, ${relativeDay(dayOf(last.startedMs), now, inText: true)}',
        forward: true,
        onTap: () => _open(WorkoutsPage(now: widget.now)),
      ),
      ValueRow(
        'Your bests',
        under: data.bests == 0 ? 'Every best you have had' : '${data.bests} new this month',
        forward: true,
        onTap: () => openBests(context, now: widget.now),
      ),
      if (data.review case final review?)
        ValueRow('Your ${review.year}', onTap: () => _open(YourYearPage(review, now: widget.now)), forward: true),
      ValueRow(
        'Look back',
        under: 'Your week, your month, your year',
        forward: true,
        onTap: () => openLookBack(context, now: widget.now),
      ),
      _weightRow(data),
      if (data.noBackup)
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Your workouts are only on this phone.', style: AppType.small.copyWith(color: context.colors.dim)),
              QuietAction('Make a backup', () => _open(const BackupPage())),
            ],
          ),
        ),
    ];
  }

  Widget _weightRow(_Data data) {
    final weight = data.weight;
    var said = 'Not written down yet';
    if (weight != null) {
      final day = relativeDay(dayOf(weight.atMs), widget.now(), inText: true);
      said = bound('${weightText(weight.grams)}, ${day == 'today' || day == 'yesterday' ? day : 'on $day'}');
    }
    return ValueRow(
      'Body weight',
      under: said,
      forward: true,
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

/// This week's days of the plan, before the first workout. Nothing without a plan.
class _PlanWeek extends StatelessWidget {
  const _PlanWeek({required this.now});
  final DateTime Function() now;

  @override
  Widget build(BuildContext context) => Loader(
    part: true,
    load: () => viewOverview(now()),
    builder: (context, week) {
      final days = barDays(week);
      if (days.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Text(bound('This week: ${plural(days.length, 'workout')} in your plan.'), style: AppType.say),
            DayBars(barMarks(days, now().weekday - 1), from: weekStart(now()), onTap: null),
          ],
        ),
      );
    },
  );
}

class _Rule extends StatelessWidget {
  const _Rule();

  @override
  Widget build(BuildContext context) =>
      Container(height: 1, margin: const EdgeInsets.fromLTRB(24, 24, 24, 0), color: context.colors.line);
}

/// The name of a part, with at most one thing to do at its right.
class _Title extends StatelessWidget {
  const _Title(this.text, {required this.action});
  final String text;
  final Widget action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
    child: SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        children: [
          Semantics(header: true, child: Text(text, style: AppType.part)),
          action,
        ],
      ),
    ),
  );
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

/// The way to a newer version, while there is one.
class _Newer extends StatelessWidget {
  const _Newer();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: newer,
    builder: (context, version, _) => version == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 16),
            child: ValueRow(
              'Brawno $version is ready',
              under: 'Get it on our website. Install it over this one: your training stays.',
              forward: true,
              onTap: () => attempt(context, () => openLink(website)),
            ),
          ),
  );
}
