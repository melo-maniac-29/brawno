import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/you/calendar_day.dart';
import 'package:fit_app/you/dates.dart';
import 'package:fit_app/you/parts.dart';
import 'package:fit_app/you/past_workout_page.dart';
import 'package:fit_app/you/settings_page.dart';
import 'package:fit_app/you/workouts_page.dart';
import 'package:material_ui/material_ui.dart';

typedef _Month = ({DateTime month, List<WorkoutSummary> inGrid, List<WorkoutSummary> recent});

class YouTab extends StatefulWidget {
  const YouTab({super.key, this.now = DateTime.now});

  /// The clock. Tests set it.
  final DateTime Function() now;

  @override
  State<YouTab> createState() => _YouTabState();
}

class _YouTabState extends State<YouTab> with Reloads<YouTab, _Month> {
  /// Null means the current month, also after it rolls over.
  DateTime? _chosen;
  late final AppLifecycleListener _lifecycle;

  DateTime get _thisMonth => DateTime(widget.now().year, widget.now().month);
  DateTime get _month => _chosen ?? _thisMonth;

  @override
  void initState() {
    super.initState();
    // "Today" may be another day by the time the app comes back.
    _lifecycle = AppLifecycleListener(onResume: reload);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Future<_Month> fetch() async {
    final month = _month;
    final from = weekStart(month);
    final lastWeek = weekStart(DateTime(month.year, month.month, daysIn(month)));
    final to = DateTime(lastWeek.year, lastWeek.month, lastWeek.day + 7);
    final inGrid = store.workoutsBetween(fromMs: from.millisecondsSinceEpoch, toMs: to.millisecondsSinceEpoch);
    final recent = store.workouts(limit: 3);
    return (month: month, inGrid: await inGrid, recent: await recent);
  }

  void _move(int months) {
    final next = DateTime(_month.year, _month.month + months);
    setState(() => _chosen = next == _thisMonth ? null : next);
    reload();
  }

  void _open(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final now = widget.now();
    final month = _month;
    final loaded = data?.month == month ? data : null;
    final c = context.colors;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 7, 20, 7),
          child: SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Previous month',
                      onPressed: () => _move(-1),
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Flexible(
                      child: Semantics(
                        header: true,
                        child: Text(monthName(month, now), style: Theme.of(context).textTheme.titleMedium),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Next month',
                      onPressed: month.isBefore(_thisMonth) ? () => _move(1) : null,
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: TextAction('Settings', () => _open(const SettingsPage())),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(bottom: 20),
            children: [
              if (problem != null) ErrorNote(problem!, reload),
              if (loaded != null) Say(monthSentence(month, [for (final w in loaded.inGrid) dayOf(w.startedMs)], now)),
              _Calendar(month: month, now: now, workouts: loaded?.inGrid ?? const []),
              if (loaded != null && loaded.recent.isEmpty) ...[
                const SizedBox(height: 24),
                const ExerciseLine(['dumbbell-bench-press', 'barbell-squat', 'dumbbell-curl']),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                  child: Text('Finish a workout and it shows up here.', style: TextStyle(color: c.dim)),
                ),
              ],
              if (data != null && data!.recent.isNotEmpty) ...[
                const SectionTitle('Recent'),
                for (final summary in data!.recent)
                  WorkoutBlock(
                    summary,
                    key: ValueKey(summary.id),
                    now: now,
                    onTap: () => openPastWorkout(context, summary.id, now: widget.now),
                  ),
                InkWell(
                  onTap: () => _open(WorkoutsPage(now: widget.now)),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 56),
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    alignment: Alignment.centerLeft,
                    child: Text('All workouts', style: Theme.of(context).textTheme.labelLarge),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// The month as a grid, weeks starting on Monday. A trained day shows the first letter of the workout.
class _Calendar extends StatelessWidget {
  const _Calendar({required this.month, required this.now, required this.workouts});
  final DateTime month, now;
  final List<WorkoutSummary> workouts;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final small = Theme.of(context).textTheme.bodySmall!.copyWith(color: c.dim);

    // Oldest first, so the earliest workout of a day gives the letter.
    final names = <int, List<String>>{};
    final legend = <String, Set<String>>{};
    for (final workout in workouts.reversed) {
      final day = dayOf(workout.startedMs);
      if (day.month != month.month) continue;
      names.putIfAbsent(day.day, () => []).add(workout.name);
      legend.putIfAbsent(_letter(workout.name), () => {}).add(workout.name);
    }

    final cells = <Widget>[
      for (var i = 0; i < leadingBlanks(month); i++) const SizedBox(),
      for (var day = 1; day <= daysIn(month); day++)
        CalendarDay(
          DateTime(month.year, month.month, day),
          now: now,
          workouts: names[day] ?? const [],
          letter: names[day] == null ? null : _letter(names[day]!.first),
        ),
    ];
    while (cells.length % 7 != 0) {
      cells.add(const SizedBox());
    }

    Widget row(List<Widget> children) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(spacing: 4, children: [for (final child in children) Expanded(child: child)]),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            children: [
              ExcludeSemantics(
                child: row([
                  for (final letter in ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                    Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(letter, style: small),
                      ),
                    ),
                ]),
              ),
              for (var i = 0; i < cells.length; i += 7) row(cells.sublist(i, i + 7)),
            ],
          ),
        ),
        if (legend.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
            child: Text(
              [for (final entry in legend.entries) '${entry.key} ${entry.value.join(' and ')}'].join(', '),
              style: small,
            ),
          ),
      ],
    );
  }

  static String _letter(String name) => name.characters.first.toUpperCase();
}
