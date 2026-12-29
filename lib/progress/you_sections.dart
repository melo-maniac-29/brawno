/// What You shows of progress: weeks in a row, the sets of this week, the main lifts and body weight.
library;

import 'dart:math';

import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/progress/body_weight_page.dart';
import 'package:fit_app/progress/graph.dart';
import 'package:fit_app/progress/series.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/shapes.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show Int64List;
import 'package:material_ui/material_ui.dart';

/// Ten years back is as far as a run is counted.
const _runWeeks = 520;

/// The parts of the body, in the order they are listed.
const _groups = ['Chest', 'Back', 'Legs', 'Shoulders', 'Arms', 'Core'];

/// Stays built when scrolled away: loading again each time it came back would make the page jump.
abstract class _Kept<T extends StatefulWidget> extends State<T> with AutomaticKeepAliveClientMixin<T> {
  @override
  bool get wantKeepAlive => true;
}

TextStyle _dim(BuildContext context) => Theme.of(context).textTheme.bodySmall!.copyWith(color: context.colors.dim);

/// "2026-12-29", as the core takes dates.
String _date(DateTime day) => '${day.year}-${'${day.month}'.padLeft(2, '0')}-${'${day.day}'.padLeft(2, '0')}';

typedef _Training = ({bool trained, int run, List<MuscleSets> muscles, LowGroup? low});

/// Weeks in a row, and the sets of this week for each part of the body.
class YouTraining extends StatefulWidget {
  const YouTraining({super.key, required this.now});
  final DateTime Function() now;

  @override
  State<YouTraining> createState() => _YouTrainingState();
}

class _YouTrainingState extends _Kept<YouTraining> {
  /// The part of the body whose muscles are shown.
  String? _open;

  Future<_Training> _load() async {
    final now = widget.now();
    final week = weekStart(now);
    // Built from the date, so a clock change does not shift a day.
    DateTime day(int from) => DateTime(week.year, week.month, week.day + from);
    final days = [for (var i = 0; i <= 7; i++) day(i).millisecondsSinceEpoch];
    if ((await store.workouts(limit: 1)).isEmpty) {
      return (trained: false, run: 0, muscles: <MuscleSets>[], low: null);
    }
    return (
      trained: true,
      run: await store.weeksInARow(
        weekStartsMs: Int64List.fromList([for (var i = 0; i < _runWeeks; i++) day(-7 * i).millisecondsSinceEpoch]),
      ),
      muscles: await store.muscleSets(fromMs: days.first, toMs: days.last),
      low: await store.lowGroup(
        dayStartsMs: Int64List.fromList(days),
        dates: [for (var i = 0; i < 7; i++) _date(day(i))],
        today: now.weekday - DateTime.monday,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Loader(load: _load, builder: _body);
  }

  Widget _body(BuildContext context, _Training data) {
    final text = Theme.of(context).textTheme;
    if (!data.trained) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          const ExerciseLine(['dumbbell-bench-press', 'barbell-squat', 'dumbbell-curl']),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
            child: Text('Finish a workout and it shows up here.', style: TextStyle(color: context.colors.dim)),
          ),
        ],
      );
    }
    final sets = <String, int>{for (final group in _groups) group: 0};
    for (final muscle in data.muscles) {
      sets[muscle.group] = (sets[muscle.group] ?? 0) + muscle.sets;
    }
    // A bar for one set should not look like a full week.
    final most = sets.values.fold(10, max);
    final low = data.low;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
          child: data.run == 0
              ? Text('Finish a workout this week to start a new run.', style: text.headlineMedium)
              : MergeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(plural(data.run, 'week'), style: text.headlineLarge!.copyWith(fontSize: 56)),
                      ),
                      Text('of training in a row', style: TextStyle(color: context.colors.dim)),
                    ],
                  ),
                ),
        ),
        const SectionTitle('Sets for each muscle this week'),
        if (data.muscles.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text('No sets yet since Monday.', style: _dim(context)),
          )
        else ...[
          for (final MapEntry(key: group, value: count) in sets.entries)
            ..._group(context, group, count, most, [
              for (final m in data.muscles)
                if (m.group == group) m,
            ]),
        ],
        if (low != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
            child: Text(_lowText(low), style: _dim(context)),
          ),
        if (data.muscles.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
            child: Text('Since Monday, counted for the main muscle of each exercise.', style: _dim(context)),
          ),
      ],
    );
  }

  String _lowText(LowGroup low) {
    final are = const {'Legs', 'Shoulders', 'Arms'}.contains(low.group) ? 'are' : 'is';
    final said = '${low.group} $are low so far.';
    final day = low.day;
    if (day == null) return said;
    final week = weekStart(widget.now());
    final date = DateTime(week.year, week.month, week.day + day);
    final today = date == DateTime(widget.now().year, widget.now().month, widget.now().day);
    // Within this week a day is named alone.
    final name = today ? 'Today' : fullDay(date, widget.now()).split(' ').first;
    return '$said $name is ${low.routine}.';
  }

  /// The row of one part of the body, and under it its muscles when it is open.
  List<Widget> _group(BuildContext context, String group, int sets, int most, List<MuscleSets> muscles) {
    // Nothing more to show where the one muscle is the part itself.
    final more = muscles.any((m) => m.muscle != group);
    final open = more && _open == group;
    return [
      _bar(
        context,
        group,
        sets,
        most,
        more: more ? open : null,
        onTap: more ? () => setState(() => _open = open ? null : group) : null,
      ),
      if (open)
        for (final m in muscles) _bar(context, muscleName(m.muscle), m.sets, most, fine: true),
    ];
  }

  /// A name, a slanted bar and the count. [more] says whether what is under it shows.
  Widget _bar(
    BuildContext context,
    String name,
    int sets,
    int most, {
    bool? more,
    bool fine = false,
    VoidCallback? onTap,
  }) {
    final c = context.colors;
    final large = isBigText(context);
    final label = Text(name, style: fine ? _dim(context) : null);
    final count = Text(plural(sets, 'set'), style: _dim(context));
    final chevron = SizedBox(
      width: 24,
      child: more == null ? null : Icon(more ? Icons.expand_less : Icons.expand_more, size: 20, color: c.dim),
    );
    final bar = Container(
      height: fine ? 6 : 12,
      clipBehavior: Clip.antiAlias,
      decoration: ShapeDecoration(color: c.up2, shape: const SlantBorder(radius: 2)),
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: sets / most,
        heightFactor: 1,
        child: ColoredBox(color: fine ? c.dim : c.ink),
      ),
    );
    final row = Container(
      constraints: BoxConstraints(minHeight: onTap == null ? 36 : 48),
      padding: EdgeInsets.fromLTRB(fine ? 40 : 24, 4, 16, 4),
      alignment: Alignment.center,
      child: large
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 4,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Wrap(alignment: WrapAlignment.spaceBetween, spacing: 16, children: [label, count]),
                    ),
                    chevron,
                  ],
                ),
                bar,
              ],
            )
          : Row(
              spacing: 12,
              children: [
                SizedBox(width: fine ? 76 : 92, child: label),
                Expanded(child: bar),
                SizedBox(
                  width: 56,
                  child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: count),
                ),
                chevron,
              ],
            ),
    );
    return Semantics(
      container: true,
      excludeSemantics: true,
      button: onTap != null,
      expanded: more,
      onTap: onTap,
      label: '$name, ${plural(sets, 'set')}',
      child: onTap == null ? row : InkWell(onTap: onTap, child: row),
    );
  }
}

typedef _Lift = ({Exercise exercise, Measure? measure, List<Point> points, Values? once});

/// The set that says most about a session: the heaviest, or with a counterweight the least
/// helped, then the most reps, the longest and the furthest.
Values? _best(List<Values> sets, Kind kind) {
  List<int> rank(Values v) => [
    (v.weightGrams ?? 0) * (kind == Kind.bodyweightAssisted ? -1 : 1),
    v.reps ?? 0,
    v.durationS ?? 0,
    v.distanceM ?? 0,
  ];
  int compare(List<int> a, List<int> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return a[i] - b[i];
    }
    return 0;
  }

  return sets.isEmpty ? null : sets.reduce((a, b) => compare(rank(a), rank(b)) >= 0 ? a : b);
}

/// The exercises done in most workouts of the last 3 months, each with its weight and gain.
class YouLifts extends StatefulWidget {
  const YouLifts({super.key, required this.now});
  final DateTime Function() now;

  @override
  State<YouLifts> createState() => _YouLiftsState();
}

class _YouLiftsState extends _Kept<YouLifts> {
  /// Null before the first workout.
  Future<List<_Lift>?> _load() async {
    final from = rangeStart(3, widget.now());
    if ((await store.workouts(limit: 1)).isEmpty) return null;
    final lifts = <_Lift>[];
    for (final done in await store.mostDone(fromMs: from, limit: 3)) {
      final progress = await store.exerciseProgress(id: done.exercise.id, fromMs: from);
      final measure = measuresFor(done.exercise, progress).firstOrNull;
      final points = measure == null ? const <Point>[] : series(progress, measure);
      // With one time there is nothing to compare, so say what was done.
      final latest = points.length == 1
          ? await store.exerciseHistory(exerciseId: done.exercise.id, limit: 1)
          : const <ExerciseSession>[];
      lifts.add((
        exercise: done.exercise,
        measure: measure,
        points: points,
        once: _best([for (final s in latest) ...s.sets], done.exercise.kind),
      ));
    }
    return lifts;
  }

  static bool _better(_Lift lift) {
    if (lift.points.length < 2) return false;
    final difference = lift.points.last.value - lift.points.first.value;
    return lowerIsBetter(lift.measure!, lift.exercise.kind) ? difference < 0 : difference > 0;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Loader(
      load: _load,
      builder: (context, lifts) => lifts == null
          ? const SizedBox.shrink()
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Only what has grown is called stronger.
                SectionTitle(lifts.any(_better) ? 'Getting stronger' : 'Your main lifts'),
                for (final lift in lifts) _lift(context, lift),
                if (lifts.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Text('Nothing done in the last 3 months.', style: TextStyle(color: context.colors.dim)),
                  ),
              ],
            ),
    );
  }

  Widget _lift(BuildContext context, _Lift lift) {
    final now = widget.now();
    final e = lift.exercise;
    final measure = lift.measure;
    final help = measure != null && lowerIsBetter(measure, e.kind);
    String format(int n) => measureText(measure!, e, n);
    final gain = measure == null ? null : gainText(lift.points, format);
    final String says;
    if (lift.points.isEmpty) {
      says = 'Nothing to compare yet';
    } else {
      final value = '${format(lift.points.last.value)}${help ? ' help' : ''}';
      final units = settings.value;
      says = lift.once == null
          ? '$value, ${gain == null ? 'the same ' : ''}since ${sinceText(lift.points.first.ms, now)}'
          : '${setText(e.kind, lift.once!, pounds: units.pounds, miles: units.miles, carry: isLoadedCarry(e))}, '
                '${relativeDay(dayOf(lift.points.last.ms), now, inText: true)}';
    }
    final won = gain == null ? null : Text(gain, style: Theme.of(context).textTheme.titleSmall);
    return MergeSemantics(
      child: Ruled(
        minHeight: 76,
        onTap: () => openExercise(context, e.id),
        child: Row(
          spacing: 16,
          children: [
            SizedBox(width: 64, height: 60, child: ExerciseImage(pictureId(e))),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(e.name, style: Theme.of(context).textTheme.titleSmall),
                  Text(says, style: _dim(context)),
                  // Large words need the width.
                  if (isBigText(context)) ?won,
                ],
              ),
            ),
            if (!isBigText(context)) ?won,
          ],
        ),
      ),
    );
  }
}

/// Body weight, with its page a tap away.
class YouWeight extends StatefulWidget {
  const YouWeight({super.key, required this.now});
  final DateTime Function() now;

  @override
  State<YouWeight> createState() => _YouWeightState();
}

class _YouWeightState extends _Kept<YouWeight> {
  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Loader(
      load: () => latestWeights(rangeStart(3, widget.now())),
      builder: (context, weights) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [const SectionTitle('Body weight'), _weight(context, weights, widget.now())],
      ),
    );
  }

  Widget _weight(BuildContext context, List<BodyWeight> weights, DateTime now) {
    final last = weights.lastOrNull;
    final points = [for (final w in weights) (ms: w.atMs, value: w.grams)];
    return MergeSemantics(
      child: Ruled(
        minHeight: 76,
        onTap: () => openBodyWeight(context, now: widget.now),
        child: Row(
          spacing: 16,
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    last == null ? 'Not logged yet' : weightText(last.grams),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  Text(
                    last == null ? 'Add your weight' : capitalised(relativeDay(dayOf(last.atMs), now, inText: true)),
                    style: _dim(context),
                  ),
                ],
              ),
            ),
            if (points.length > 1 && !isBigText(context)) SparkLine(points, now: now),
          ],
        ),
      ),
    );
  }
}
