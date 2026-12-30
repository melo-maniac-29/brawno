import 'package:fit_app/coach/entries.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/profile_page.dart';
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
    final header = PageTop(title: 'You', action: SlantButton('Settings', () => _open(const SettingsPage())));

    final months = Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 8, 0),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(monthName(month, now), style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
          IconButton(
            tooltip: 'Previous month',
            color: context.colors.ink,
            onPressed: () => _move(-1),
            icon: const Icon(Icons.chevron_left),
          ),
          IconButton(
            tooltip: 'Next month',
            color: context.colors.ink,
            onPressed: month.isBefore(_thisMonth) ? () => _move(1) : null,
            icon: const Icon(Icons.chevron_right),
          ),
        ],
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
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  if (online != null)
                    Ruled(
                      line: false,
                      onTap: () => _open(const ProfilePage()),
                      child: const Row(
                        children: [
                          Expanded(child: Text('Profile and publishing')),
                          Icon(Icons.chevron_right),
                        ],
                      ),
                    ),
                  const CoachRows(),
                  YouTraining(key: const ValueKey('training'), now: widget.now),
                  YouLifts(key: const ValueKey('lifts'), now: widget.now),
                  months,
                  if (loaded != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
                      child: Text(
                        monthSentence(month, [for (final w in loaded.inGrid) dayOf(w.startedMs)], now),
                        style: TextStyle(color: context.colors.dim),
                      ),
                    ),
                  _Calendar(month: month, now: now, workouts: loaded?.inGrid ?? const []),
                  YouWeight(key: const ValueKey('weight'), now: widget.now),
                  if (data.recent.isNotEmpty) ...[
                    const SectionTitle('Recent workouts'),
                    for (final summary in data.recent)
                      WorkoutBlock(
                        summary,
                        key: ValueKey(summary.id),
                        now: now,
                        onTap: () => openPastWorkout(context, summary.id, now: widget.now),
                      ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: SlantButton('All workouts', () => _open(WorkoutsPage(now: widget.now)), wide: true),
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The month as a grid.
class _Calendar extends StatelessWidget {
  const _Calendar({required this.month, required this.now, required this.workouts});
  final DateTime month, now;
  final List<WorkoutSummary> workouts;

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodyLarge!.copyWith(color: context.colors.dim);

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
              for (final letter in weekdayLetters)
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
