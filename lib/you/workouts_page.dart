import 'dart:math';

import 'package:fit_app/app.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/you/past_workout_page.dart';
import 'package:fit_app/you/workout_block.dart';
import 'package:material_ui/material_ui.dart';

const _page = 20;

/// Every finished workout, newest first, grouped by month and loaded a page at a time.
class WorkoutsPage extends StatefulWidget {
  const WorkoutsPage({super.key, this.now = DateTime.now});
  final DateTime Function() now;

  @override
  State<WorkoutsPage> createState() => _WorkoutsPageState();
}

class _WorkoutsPageState extends State<WorkoutsPage> {
  var _list = <WorkoutSummary>[];
  var _more = true;
  var _loading = false;
  String? _problem;
  var _generation = 0;

  @override
  void initState() {
    super.initState();
    dataChanged.addListener(_reload);
    _load();
  }

  @override
  void dispose() {
    dataChanged.removeListener(_reload);
    super.dispose();
  }

  /// Loads again as far as was already shown, so the place in the list is kept.
  void _reload() => _load(again: true);

  Future<void> _load({bool again = false}) async {
    if (_loading && !again) return;
    _loading = true;
    final generation = ++_generation;
    final kept = again ? <WorkoutSummary>[] : _list;
    final limit = again ? max(_page, _list.length) : _page;
    try {
      // One millisecond past the last one, so another that started at the same moment is not skipped.
      final found = await store.workouts(beforeMs: kept.isEmpty ? null : kept.last.startedMs + 1, limit: limit);
      if (!mounted || generation != _generation) return;
      final seen = {for (final w in kept) w.id};
      final fresh = [
        for (final w in found)
          if (!seen.contains(w.id)) w,
      ];
      setState(() {
        _list = [...kept, ...fresh];
        _more = found.length == limit && fresh.isNotEmpty;
        _problem = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _problem = errorText(error);
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.now();
    return SubPage(
      top: TopBar(left: TextAction('Back', () => Navigator.pop(context)), title: 'Workouts'),
      child: _list.isEmpty && !_more
          ? Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                  'No workouts yet. Finish one and it shows up here.',
                  style: TextStyle(color: context.colors.dim),
                ),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.only(bottom: 20),
              itemCount: _list.length + (_problem == null ? 0 : 1),
              itemBuilder: (context, i) {
                if (i == _list.length) return ErrorNote(_problem!, _load);
                if (i == _list.length - 1 && _more && _problem == null) _load();
                final summary = _list[i];
                final month = monthName(dayOf(summary.startedMs), now);
                final block = WorkoutBlock(
                  summary,
                  key: ValueKey(summary.id),
                  now: now,
                  onTap: () => openPastWorkout(context, summary.id, now: widget.now),
                );
                if (i > 0 && monthName(dayOf(_list[i - 1].startedMs), now) == month) return block;
                return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [SectionTitle(month), block]);
              },
            ),
    );
  }
}
