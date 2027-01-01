import 'dart:math';

import 'package:fit_app/app.dart';
import 'package:fit_app/progress/source.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/you/past_workout_page.dart';
import 'package:fit_app/you/workout_block.dart';
import 'package:material_ui/material_ui.dart';

const _page = 20;

/// Every finished workout, newest first, grouped by month and loaded a page at a time.
class WorkoutsPage extends StatefulWidget {
  const WorkoutsPage({super.key, this.now = DateTime.now, this.source = const Source(), this.title = 'All workouts'});
  final DateTime Function() now;
  final Source source;
  final String title;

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
      final last = kept.lastOrNull;
      final found = await widget.source.workouts(beforeMs: last?.startedMs, beforeId: last?.id, limit: limit);
      if (!mounted || generation != _generation) return;
      setState(() {
        _list = [...kept, ...found];
        _more = found.length == limit;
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
    final title = PageTitle(widget.title);
    return SubPage(
      top: const PageHead(),
      child: _list.isEmpty && !_more
          ? ListView(
              padding: const EdgeInsets.only(bottom: 16),
              children: [
                title,
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                  child: Text(
                    widget.source.own ? 'None yet. Your workouts show here.' : 'No backup yet.',
                    style: AppType.say,
                  ),
                ),
                if (widget.source.own)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: BigButton('Go to Today', () {
                      Navigator.of(context).popUntil((route) => route.isFirst);
                      homeTab.value = HomeTab.today.index;
                    }),
                  ),
              ],
            )
          : ListView.builder(
              padding: const EdgeInsets.only(bottom: 20),
              itemCount: 1 + _list.length + (_problem == null ? 0 : 1),
              itemBuilder: (context, at) {
                if (at == 0) return title;
                final i = at - 1;
                if (i == _list.length) return ErrorNote(_problem!, _load);
                if (i == _list.length - 1 && _more && _problem == null) _load();
                final summary = _list[i];
                final month = monthName(dayOf(summary.startedMs), now);
                final row = WorkoutRow(
                  summary,
                  key: ValueKey(summary.id),
                  now: now,
                  underMonth: true,
                  onTap: () => openPastWorkout(context, summary.id, now: widget.now, source: widget.source),
                );
                if (i > 0 && monthName(dayOf(_list[i - 1].startedMs), now) == month) return row;
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [SectionTitle(month), row]);
              },
            ),
    );
  }
}
