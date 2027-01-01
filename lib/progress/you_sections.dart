/// What You shows of the lifts: what got stronger, or else what is done most.
library;

import 'package:fit_app/library/how.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/progress/history_page.dart';
import 'package:fit_app/progress/series.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/rows.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// How many are listed, and how many of the most done are looked at for them.
const _shown = 3, _looked = 8;

typedef Lift = ({Exercise exercise, Measure? measure, List<Point> points, Values? once});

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

bool _grew(Lift lift) {
  if (lift.points.length < 2) return false;
  final difference = lift.points.last.value - lift.points.first.value;
  // Alike as written is alike.
  if (measureText(lift.measure!, lift.exercise, lift.points.first.value) ==
      measureText(lift.measure!, lift.exercise, lift.points.last.value)) {
    return false;
  }
  return lowerIsBetter(lift.measure!, lift.exercise.kind) ? difference < 0 : difference > 0;
}

/// The exercises of the last 3 months that grew, or if none did, those done in most workouts.
Future<({bool stronger, List<Lift> lifts})> loadLifts(DateTime now) async {
  final from = rangeStart(3, now);
  final lifts = <Lift>[];
  for (final done in await store.mostDone(fromMs: from, limit: _looked)) {
    final progress = await store.exerciseProgress(id: done.exercise.id, fromMs: from);
    var measure = measuresFor(done.exercise, progress).firstOrNull;
    // With the weight left off the last time, it is the reps that say how it is now.
    if (measure == Measure.weight && noWeightAdded(done.exercise.kind, progress.last.weightGrams)) {
      measure = Measure.reps;
    }
    final points = measure == null ? const <Point>[] : series(progress, measure);
    // With one time there is nothing to compare, so say what was done.
    final latest = points.length == 1
        ? await store.exerciseHistory(exerciseId: done.exercise.id, limit: 1, workOnly: true)
        : const <ExerciseSession>[];
    lifts.add((
      exercise: done.exercise,
      measure: measure,
      points: points,
      once: _best([for (final s in latest) ...s.sets], done.exercise.kind),
    ));
  }
  final grown = lifts.where(_grew).take(_shown).toList();
  if (grown.isNotEmpty) return (stronger: true, lifts: grown);
  return (stronger: false, lifts: lifts.take(_shown).toList());
}

/// Units in full, for a screen reader.
String _spoken(String text) => text.replaceAll(RegExp(r'\bkg\b'), 'kilograms').replaceAll(RegExp(r'\blb\b'), 'pounds');

/// One lift: its name, how it is now, and what it gained.
class LiftRow extends StatelessWidget {
  const LiftRow(this.lift, {super.key, required this.stronger, required this.now});
  final Lift lift;
  final bool stronger;
  final DateTime Function() now;

  @override
  Widget build(BuildContext context) {
    final at = now();
    final e = lift.exercise;
    final measure = lift.measure;
    final points = lift.points;
    final help = measure != null && lowerIsBetter(measure, e.kind);
    String format(int n) => measureText(measure!, e, n);

    var under = 'Do it twice to compare';
    String? right;
    var says = under;
    if (points.isNotEmpty) {
      final value = '${valueText(measure!, e, points.last.value)}${help ? ' help' : ''}';
      final since = sinceText(points.first.ms, at);
      if (stronger) {
        final by = format((points.last.value - points.first.value).abs());
        // With less help, the line under it says "help".
        right = help ? '−$by' : '+$by';
        under = '$value now, since $since';
        says = '$by ${help ? 'less help' : 'more'}, $value now, since $since';
      } else if (lift.once == null) {
        right = valueText(measure, e, points.last.value);
        under = '${help ? 'help, ' : ''}since $since';
        says = '$value now, since $since';
      } else {
        final day = relativeDay(dayOf(points.last.ms), at, inText: true);
        final reps = measure != Measure.reps ? lift.once!.reps : null;
        right = valueText(measure, e, points.last.value);
        under = '${help ? 'help, ' : ''}${reps == null ? '' : '${plural(reps, 'time')}, '}$day';
        says = '$value, ${reps == null ? '' : '${plural(reps, 'time')}, '}$day';
      }
    }

    void open() => openExerciseHistory(context, e.id, now: now);
    return Semantics(
      container: true,
      button: true,
      excludeSemantics: true,
      label: _spoken('${listName(e)}, $says'),
      onTap: open,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: PictureRow(
          listName(e),
          picture: IgnorePointer(child: ExerciseImage(pictureId(e), height: PictureRow.round)),
          under: under,
          value: right,
          onTap: open,
        ),
      ),
    );
  }
}
