/// "Do I go often enough?": the workouts in all, the weeks with one, and a dot for each week.
library;

import 'dart:math';

import 'package:fit_app/progress/series.dart';
import 'package:fit_app/week/week.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/progress/graph.dart' show GraphStyle;
import 'package:fit_app/progress/look_back.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show Int64List;
import 'package:material_ui/material_ui.dart';

/// Ten years back is as far as a run is counted.
const _runWeeks = 520;

/// The Monday [back] weeks before the week of [now]. Built from the date, so a clock change does
/// not shift it.
DateTime mondayBack(DateTime now, int back) {
  final monday = weekStart(now);
  return DateTime(monday.year, monday.month, monday.day - 7 * back);
}

Future<Going> loadGoing(DateTime now) => store.going(
  weekStartsMs: Int64List.fromList([for (var i = 0; i < _runWeeks; i++) mondayBack(now, i).millisecondsSinceEpoch]),
);

/// "You trained in 10 of the last 12 weeks". A week before the first workout is not counted.
String weeksOfText(Going going) {
  final with_ = going.weeks.where((n) => n > 0).length;
  return 'You trained in $with_ of the last ${going.weeks.length} weeks';
}

/// The first week: its bars, and how many of the training days are done.
typedef _First = ({List<DayBar> bars, int done, int planned});

Future<({Going going, _First? first})> _load(DateTime now) async {
  final going = await loadGoing(now);
  if (going.weeks.length > 1 || going.workouts == 0) return (going: going, first: null);
  final days = barDays(await viewOverview(dayOf(now.millisecondsSinceEpoch)));
  final bars = barMarks(days, now.weekday - 1);
  return (going: going, first: (bars: bars, done: bars.where((d) => d.done).length, planned: bars.length));
}

/// The part of You that answers how often: the count, then the weeks with a workout, or the first
/// week day by day. Nothing before the first workout. A bar opens its week.
class GoingPart extends StatelessWidget {
  const GoingPart({super.key, this.now = DateTime.now, this.since});
  final DateTime Function() now;

  /// The day of the first workout.
  final DateTime? since;

  @override
  Widget build(BuildContext context) => Loader(
    part: true,
    of: since,
    load: () => _load(now()),
    builder: (context, data) => data.going.workouts == 0 ? const SizedBox.shrink() : _body(context, data),
  );

  Widget _body(BuildContext context, ({Going going, _First? first}) data) {
    final at = now();
    final c = context.colors;
    final (:going, :first) = data;
    final count = going.workouts;
    final from = since;
    // A first day this close is named; further back the month says it.
    final when = from == null
        ? null
        : 'since ${daysBetween(from.millisecondsSinceEpoch, at.millisecondsSinceEpoch) < 35 ? '${from.day} ${monthName(from, at)}' : monthName(from, at)}';
    final word = count == 1 ? 'workout' : 'workouts';
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            header: true,
            excludeSemantics: true,
            label: [plural(count, 'workout'), ?when].join(' '),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: 16,
              children: [
                // Huge already: large words leave it be.
                MediaQuery.withNoTextScaling(child: Headline('$count', AppType.count)),
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(word, style: AppType.say),
                      if (when != null) Text(when, style: AppType.small.copyWith(color: c.dim)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          if (first != null) ...[
            Text(
              first.planned == 0 || first.done == 0
                  ? 'This is your first week.'
                  : 'Your first week: ${first.done} of ${first.planned} done.',
              style: AppType.say,
            ),
            const SizedBox(height: 12),
            DayBars(first.bars, from: weekStart(at), onTap: null),
          ] else ...[
            Text(bound('${weeksOfText(going)}.'), style: AppType.list),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: _Bars(going.weeks, now: at),
            ),
            if (going.inARow >= 3)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text('${going.inARow} weeks in a row.', style: AppType.small.copyWith(color: c.dim)),
              ),
          ],
        ],
      ),
    );
  }
}

/// A bar for each week, as high as it had workouts of the most in any, and a small tick for none.
/// One thing to tap, as a week is too narrow for a finger of its own: a touch opens the week under
/// it, and without a touch it opens Look back.
class _Bars extends StatelessWidget {
  const _Bars(this.weeks, {required this.now});
  final List<int> weeks;
  final DateTime now;

  static const _slot = 28.5;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final most = weeks.fold(1, max);
    DateTime monday(int i) => mondayBack(now, weeks.length - 1 - i);
    void all() => openLookBack(context, now: () => now);
    return LayoutBuilder(
      builder: (context, size) {
        final slot = min(_slot, size.maxWidth / max(12, weeks.length));
        return Semantics(
          container: true,
          excludeSemantics: true,
          button: true,
          onTap: all,
          label: [
            'Workouts by week.',
            for (final (i, n) in weeks.indexed) 'Week of ${monday(i).day} ${monthName(monday(i), now)}: $n.',
          ].join(' '),
          child: InkWell(
            onTapUp: (at) {
              final i = at.localPosition.dx ~/ slot;
              if (i < weeks.length && weeks[i] > 0) openWeek(context, monday(i), now: () => now);
            },
            onTap: () {},
            child: SizedBox(
              height: 56,
              width: slot * weeks.length,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final (i, n) in weeks.indexed)
                    SizedBox(
                      width: slot,
                      child: Align(
                        alignment: Alignment.bottomLeft,
                        heightFactor: 1,
                        child: Container(
                          width: slot * 0.56,
                          height: n == 0 ? 3 : max(10.0, 56.0 * n / most),
                          decoration: BoxDecoration(
                            // This week is the one that can still grow.
                            color: n == 0 ? c.planned : (i == weeks.length - 1 ? c.hot : GraphStyle.mark(c)),
                            borderRadius: BorderRadius.circular(n == 0 ? 1 : 4),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
