/// What You shows of the lifts: the three done most, and how they have gone.
library;

import 'package:fit_app/library/how.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/progress/graph.dart';
import 'package:fit_app/progress/history_page.dart';
import 'package:fit_app/progress/series.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/rows.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// How many are listed.
const _shown = 3;

typedef Lift = ({Exercise exercise, Measure? measure, List<Point> points, Values? once, String? said, bool up});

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

/// The three exercises done in most workouts of the last 8 weeks, those that went up first. Each
/// says its last 3 months.
Future<({bool stronger, List<Lift> lifts})> loadLifts(DateTime now) async {
  final chosen = DateTime(now.year, now.month, now.day - 56).millisecondsSinceEpoch;
  final from = rangeStart(3, now);
  final lifts = <Lift>[];
  for (final done in await store.mostDone(fromMs: chosen, limit: _shown)) {
    final progress = await store.exerciseProgress(id: done.exercise.id, fromMs: from);
    if (progress.isEmpty) continue;
    var measure = measuresFor(done.exercise, progress).firstOrNull;
    // With the weight left off the last time, it is the reps that say how it is now.
    if (measure == Measure.weight && noWeightAdded(done.exercise.kind, progress.last.weightGrams)) {
      measure = Measure.reps;
    }
    final points = measure == null ? const <Point>[] : series(progress, measure);
    final compared = measure == null ? null : thenAndNow(done.exercise, measure, progress, now);
    // With nothing to compare, say what was done.
    final latest = compared == null
        ? await store.exerciseHistory(exerciseId: done.exercise.id, limit: 1, workOnly: true)
        : const <ExerciseSession>[];
    lifts.add((
      exercise: done.exercise,
      measure: measure,
      points: points,
      once: _best([
        for (final s in latest)
          for (final (i, set) in s.sets.indexed)
            if (s.setTypes[i] != SetType.warmUp) set,
      ], done.exercise.kind),
      said: compared?.said,
      up: compared?.up ?? false,
    ));
  }
  final sorted = [...lifts.where((l) => l.up), ...lifts.where((l) => !l.up)];
  return (stronger: sorted.any((l) => l.up), lifts: sorted);
}

/// Units in full, for a screen reader.
String _spoken(String text) => text.replaceAll(RegExp(r'\bkg\b'), 'kilograms').replaceAll(RegExp(r'\blb\b'), 'pounds');

/// One lift: its name, what it has done in a sentence, and its small hill.
class LiftRow extends StatelessWidget {
  const LiftRow(this.lift, {super.key, required this.now});
  final Lift lift;
  final DateTime Function() now;

  @override
  Widget build(BuildContext context) {
    final at = now();
    final e = lift.exercise;
    final measure = lift.measure;
    final points = lift.points;
    var under = lift.said;
    if (under == null && measure != null && points.isNotEmpty) {
      final help = lowerIsBetter(measure, e.kind) ? ' of help' : '';
      final reps = measure == Measure.reps ? null : lift.once?.reps;
      final day = relativeDay(dayOf(points.last.ms), at, inText: true);
      under = [
        if (points.length == 1) 'Once so far: ',
        '${valueText(measure, e, points.last.value)}$help',
        if (reps != null) ', ${plural(reps, 'time')}',
        ', ${day == 'today' || day == 'yesterday' ? day : 'on $day'}.',
      ].join();
    }
    under ??= 'Do it twice to compare.';

    void open() => openExerciseHistory(context, e.id, now: now);
    return Semantics(
      container: true,
      button: true,
      excludeSemantics: true,
      label: _spoken('${listName(e)}. $under'),
      onTap: open,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Row(
          spacing: 12,
          children: [
            Expanded(
              child: PictureRow(
                listName(e),
                picture: IgnorePointer(child: ExerciseImage(pictureId(e), height: PictureRow.round)),
                under: under,
                onTap: open,
              ),
            ),
            if (points.length > 1 && !isBigText(context))
              CustomPaint(
                size: const Size(64, 36),
                painter: HillPainter(
                  points,
                  context.colors,
                  step: groundStep(measure!),
                  lowerIsBetter: lowerIsBetter(measure, e.kind),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
