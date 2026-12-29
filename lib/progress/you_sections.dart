/// What You shows of progress: the main lifts, the sets of this week and body weight.
library;

import 'dart:math';

import 'package:fit_app/library/wording.dart';
import 'package:fit_app/progress/body_weight_page.dart';
import 'package:fit_app/progress/graph.dart';
import 'package:fit_app/progress/history_page.dart';
import 'package:fit_app/progress/series.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/shapes.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

typedef _Lift = ({Exercise exercise, Measure? measure, List<Point> points});
typedef _Week = ({bool trained, List<MuscleSets> muscles, List<BodyWeight> weights});

/// Stays built when scrolled away: loading again each time it came back would make the page jump.
abstract class _Kept<T extends StatefulWidget> extends State<T> with AutomaticKeepAliveClientMixin<T> {
  @override
  bool get wantKeepAlive => true;
}

/// The exercises done in most workouts of the last 3 months, each with its line.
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
      lifts.add((
        exercise: done.exercise,
        measure: measure,
        points: measure == null ? const [] : series(progress, measure),
      ));
    }
    return lifts;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Loader(
      load: _load,
      builder: (context, lifts) => lifts == null
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final lift in lifts) _lift(context, lift, widget.now()),
                  if (lifts.isEmpty)
                    Ruled(
                      child: Text('Nothing done in the last 3 months.', style: TextStyle(color: context.colors.dim)),
                    ),
                ],
              ),
            ),
    );
  }

  Widget _lift(BuildContext context, _Lift lift, DateTime now) {
    final e = lift.exercise;
    final measure = lift.measure;
    final help = measure != null && lowerIsBetter(measure, e.kind);
    final change = measure == null ? null : changeText(lift.points, (n) => measureText(measure, e, n), now, help: help);
    final says = change != null
        ? capitalised(change)
        : lift.points.isEmpty
        ? 'Nothing to compare yet'
        : 'Once, ${relativeDay(dayOf(lift.points.last.ms), now, inText: true)}';
    return MergeSemantics(
      child: Ruled(
        minHeight: 96,
        onTap: () => openExerciseHistory(context, e.id, now: widget.now),
        child: Row(
          spacing: 16,
          children: [
            SizedBox(width: 56, height: 64, child: ExerciseImage(pictureId(e))),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(e.name, style: Theme.of(context).textTheme.titleMedium),
                  Text(says, style: Theme.of(context).textTheme.bodySmall!.copyWith(color: context.colors.dim)),
                ],
              ),
            ),
            // Large text needs the room, and the words say it.
            if (lift.points.length > 1 && !isBigText(context)) SparkLine(lift.points, now: now, lowerIsBetter: help),
          ],
        ),
      ),
    );
  }
}

/// The sets of this week by muscle, and body weight.
class YouWeek extends StatefulWidget {
  const YouWeek({super.key, required this.now});
  final DateTime Function() now;

  @override
  State<YouWeek> createState() => _YouWeekState();
}

class _YouWeekState extends _Kept<YouWeek> {
  Future<_Week> _load() async {
    final now = widget.now();
    final week = weekStart(now);
    final next = DateTime(week.year, week.month, week.day + 7);
    return (
      trained: (await store.workouts(limit: 1)).isNotEmpty,
      muscles: await store.muscleSets(fromMs: week.millisecondsSinceEpoch, toMs: next.millisecondsSinceEpoch),
      weights: await latestWeights(rangeStart(3, now)),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Loader(load: _load, builder: _sections);
  }

  Widget _sections(BuildContext context, _Week data) {
    final small = Theme.of(context).textTheme.bodySmall!.copyWith(color: context.colors.dim);
    final most = data.muscles.fold(1, (most, m) => max(most, m.sets));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (data.trained) ...[
          const SectionTitle('Sets this week'),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(
              data.muscles.isEmpty
                  ? 'No sets yet since Monday.'
                  : 'Since Monday, counted for the main muscle of each exercise.',
              style: small,
            ),
          ),
          for (final muscle in data.muscles) _muscle(context, muscle, most),
        ],
        const SectionTitle('Body weight'),
        _weight(context, data.weights, widget.now()),
      ],
    );
  }

  Widget _muscle(BuildContext context, MuscleSets muscle, int most) {
    final count = Text('${muscle.sets}', style: const TextStyle(fontWeight: FontWeight.w700));
    final bar = Align(
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: muscle.sets / most,
        child: DecoratedBox(
          decoration: ShapeDecoration(color: context.colors.hot, shape: const SlantBorder(radius: 0)),
          child: const SizedBox(height: 8),
        ),
      ),
    );
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: '${muscle.muscle}, ${plural(muscle.sets, 'set')}',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
        child: isBigText(context)
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(alignment: WrapAlignment.spaceBetween, spacing: 16, children: [Text(muscle.muscle), count]),
                  bar,
                ],
              )
            : Row(
                spacing: 16,
                children: [
                  SizedBox(width: 112, child: Text(muscle.muscle)),
                  Expanded(child: bar),
                  SizedBox(
                    width: 32,
                    child: Align(alignment: Alignment.centerRight, child: count),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _weight(BuildContext context, List<BodyWeight> weights, DateTime now) {
    final last = weights.lastOrNull;
    final points = [for (final w in weights) (ms: w.atMs, value: w.grams)];
    return MergeSemantics(
      child: Ruled(
        minHeight: 80,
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
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(
                    last == null ? 'Add your weight' : capitalised(relativeDay(dayOf(last.atMs), now, inText: true)),
                    style: Theme.of(context).textTheme.bodySmall!.copyWith(color: context.colors.dim),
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
