/// "Do I go often enough?": the workouts in all, the weeks with one, and a dot for each week.
library;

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

/// "10 weeks with a workout out of the last 12". A week before the first workout is not counted.
String weeksOfText(Going going) {
  final with_ = going.weeks.where((n) => n > 0).length;
  return '${plural(with_, 'week')} with a workout out of the last ${going.weeks.length}';
}

/// The part of You that answers how often: "49 workouts.", the weeks, and a dot for each. Nothing before
/// the first workout. A dot opens its week.
class GoingPart extends StatelessWidget {
  const GoingPart({super.key, this.now = DateTime.now});
  final DateTime Function() now;

  @override
  Widget build(BuildContext context) => Loader(
    part: true,
    load: () => loadGoing(now()),
    builder: (context, going) => going.workouts == 0 ? const SizedBox.shrink() : _body(context, going),
  );

  Widget _body(BuildContext context, Going going) {
    final at = now();
    final c = context.colors;
    final count = going.workouts;
    final weeks = going.weeks.length;
    final lines = [
      if (count == 1) 'That is the start.',
      if (weeks > 1) '${weeksOfText(going)}.',
      if (going.inARow >= 3) '${going.inARow} weeks in a row.',
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Headline(plural(count, 'workout'), AppType.question.copyWith(fontSize: 44), header: true),
          for (final line in lines) Text(line, style: AppType.say),
          if (weeks > 1) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                for (var i = 0; i < 12; i++)
                  Expanded(
                    child: i < weeks
                        ? _Week(workouts: going.weeks[i], monday: mondayBack(at, weeks - 1 - i), now: at, colors: c)
                        : const SizedBox(),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// One week: a filled dot, or a ring for a week without a workout.
class _Week extends StatelessWidget {
  const _Week({required this.workouts, required this.monday, required this.now, required this.colors});
  final int workouts;
  final DateTime monday, now;
  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    final none = workouts == 0;
    final open = none ? null : () => openWeek(context, monday, now: () => now);
    return Semantics(
      container: true,
      excludeSemantics: true,
      button: !none,
      onTap: open,
      label: 'Week of ${monday.day} ${monthName(monday, now)}, ${plural(workouts, 'workout')}.',
      child: InkWell(
        onTap: open,
        customBorder: const CircleBorder(),
        child: SizedBox(
          height: 48,
          child: Center(
            child: Container(
              width: 12,
              height: 12,
              decoration: ShapeDecoration(
                color: none ? null : GraphStyle.mark(colors),
                shape: CircleBorder(side: none ? BorderSide(color: colors.dim, width: 2) : BorderSide.none),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
