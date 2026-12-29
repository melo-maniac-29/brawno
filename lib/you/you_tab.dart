import 'package:fit_app/progress/you_sections.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/you/calendar_day.dart';
import 'package:fit_app/you/past_workout_page.dart';
import 'package:fit_app/you/settings_page.dart';
import 'package:fit_app/you/workout_block.dart';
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

class _YouTabState extends State<YouTab> {
  /// Null means the current month, also after it rolls over.
  DateTime? _chosen;

  DateTime get _thisMonth => DateTime(widget.now().year, widget.now().month);
  DateTime get _month => _chosen ?? _thisMonth;

  Future<_Month> _load() async {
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
  }

  void _open(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final now = widget.now();
    final month = _month;
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Semantics(
                  header: true,
                  child: Text(monthName(month, now), style: Theme.of(context).textTheme.headlineSmall),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Previous month',
                      onPressed: () => _move(-1),
                      icon: const Icon(Icons.chevron_left),
                    ),
                    IconButton(
                      tooltip: 'Next month',
                      onPressed: month.isBefore(_thisMonth) ? () => _move(1) : null,
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
              ],
            ),
            TextAction('Settings', () => _open(const SettingsPage()), end: true),
          ],
        ),
      ),
    );

    return Loader(
      of: month,
      load: _load,
      header: header,
      builder: (context, data) {
        // The month on screen may be newer than what is loaded.
        final loaded = data.month == month ? data : null;
        return Column(
          children: [
            header,
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  if (loaded != null) _summary(month, [for (final w in loaded.inGrid) dayOf(w.startedMs)], now),
                  const SizedBox(height: 16),
                  _Calendar(month: month, now: now, workouts: loaded?.inGrid ?? const []),
                  YouLifts(key: const ValueKey('lifts'), now: widget.now),
                  if (loaded != null && loaded.recent.isEmpty) ...[
                    const SizedBox(height: 24),
                    const ExerciseLine(['dumbbell-bench-press', 'barbell-squat', 'dumbbell-curl']),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
                      child: Text(
                        'Finish a workout and it shows up here.',
                        style: TextStyle(color: context.colors.dim),
                      ),
                    ),
                  ],
                  if (data.recent.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    for (final summary in data.recent)
                      WorkoutBlock(
                        summary,
                        key: ValueKey(summary.id),
                        now: now,
                        onTap: () => openPastWorkout(context, summary.id, now: widget.now),
                      ),
                    Ruled(child: TextAction('All workouts', () => _open(WorkoutsPage(now: widget.now)))),
                  ],
                  YouWeek(key: const ValueKey('week'), now: widget.now),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  /// The count of the month, or a plain sentence when there is nothing to count.
  Widget _summary(DateTime month, List<DateTime> days, DateTime now) {
    final sentence = monthSentence(month, days, now);
    final count = monthFacts(month, days, now).count;
    return count == 0 ? Say(sentence) : GiantCount(count, monthWords(month, days, now), says: sentence);
  }
}

/// The month as a grid, weeks starting on Monday.
class _Calendar extends StatelessWidget {
  const _Calendar({required this.month, required this.now, required this.workouts});
  final DateTime month, now;
  final List<WorkoutSummary> workouts;

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.labelMedium!.copyWith(color: context.colors.dim);

    final names = <int, List<String>>{};
    for (final workout in workouts.reversed) {
      final day = dayOf(workout.startedMs);
      if (day.month == month.month) names.putIfAbsent(day.day, () => []).add(workout.name);
    }

    final cells = <Widget>[
      for (var i = 0; i < leadingBlanks(month); i++) const SizedBox(),
      for (var day = 1; day <= daysIn(month); day++)
        CalendarDay(DateTime(month.year, month.month, day), now: now, workouts: names[day] ?? const []),
    ];
    while (cells.length % 7 != 0) {
      cells.add(const SizedBox());
    }

    Widget row(List<Widget> children) => Row(children: [for (final child in children) Expanded(child: child)]);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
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
          const SizedBox(height: 8),
          for (var i = 0; i < cells.length; i += 7) row(cells.sublist(i, i + 7)),
        ],
      ),
    );
  }
}
