/// The sets of this week for each part of the body, and what is low.
library;

import 'dart:math';

import 'package:fit_app/library/wording.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/shapes.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/week/week.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show Int64List;
import 'package:material_ui/material_ui.dart';

/// The parts of the body, in the order they are listed.
const _groups = ['Chest', 'Back', 'Legs', 'Shoulders', 'Arms', 'Core'];

typedef ThisWeek = ({List<MuscleSets> muscles, LowGroup? low});

/// The sets since Monday, and the part of the body that has had few.
Future<ThisWeek> loadThisWeek(DateTime now) async {
  final week = weekStart(now);
  // Built from the date, so a clock change does not shift a day.
  DateTime day(int from) => DateTime(week.year, week.month, week.day + from);
  final days = [for (var i = 0; i <= 7; i++) day(i).millisecondsSinceEpoch];
  return (
    muscles: await store.muscleSets(fromMs: days.first, toMs: days.last),
    low: await store.lowGroup(
      dayStartsMs: Int64List.fromList(days),
      dates: [for (var i = 0; i < 7; i++) dateText(day(i))],
      today: now.weekday - DateTime.monday,
    ),
  );
}

/// "Legs are low so far.", and "Friday is Legs and glutes." where a day will train it.
(String, String?) lowText(LowGroup low, DateTime now) {
  final are = const {'Legs', 'Shoulders', 'Arms'}.contains(low.group) ? 'are' : 'is';
  final said = '${low.group} $are low so far.';
  final day = low.day;
  if (day == null) return (said, null);
  final week = weekStart(now);
  final date = DateTime(week.year, week.month, week.day + day);
  // Within this week a day is named alone.
  final name = date == DateTime(now.year, now.month, now.day) ? 'Today' : weekdayNames[date.weekday - 1];
  return (said, '$name is ${low.routine}.');
}

class MusclesPage extends StatefulWidget {
  const MusclesPage({super.key, this.now = DateTime.now});
  final DateTime Function() now;

  @override
  State<MusclesPage> createState() => _MusclesPageState();
}

class _MusclesPageState extends State<MusclesPage> {
  /// The part of the body whose muscles are shown.
  String? _open;

  @override
  Widget build(BuildContext context) => SubPage(
    top: const PageHead(),
    child: Loader(load: () => loadThisWeek(widget.now()), builder: _body),
  );

  Widget _body(BuildContext context, ThisWeek week) {
    final sets = <String, int>{for (final group in _groups) group: 0};
    for (final muscle in week.muscles) {
      sets[muscle.group] = (sets[muscle.group] ?? 0) + muscle.sets;
    }
    // A bar for one set should not look like a full week.
    final most = sets.values.fold(10, max);
    final low = week.low;
    final said = low == null ? null : lowText(low, widget.now());
    Widget line(Widget child, double above) => Padding(padding: EdgeInsets.fromLTRB(24, above, 24, 0), child: child);
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        const PageTitle('Muscles this week'),
        if (week.muscles.isEmpty)
          line(Text('Nothing yet since Monday.', style: AppType.say), 0)
        else
          for (final MapEntry(key: group, value: count) in sets.entries)
            _group(context, group, count, most, [
              for (final m in week.muscles)
                if (m.group == group) m,
            ]),
        if (said != null)
          line(
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: said.$1, style: AppType.weight(700, 18)),
                  if (said.$2 case final next?) TextSpan(text: ' $next'),
                ],
              ),
              style: AppType.say.copyWith(fontSize: 18),
            ),
            20,
          ),
        if (week.muscles.isNotEmpty)
          line(
            Text(
              'Counted since Monday, for the main muscle of each exercise. Tap a part to see its muscles.',
              style: AppType.small.copyWith(color: context.colors.dim),
            ),
            8,
          ),
      ],
    );
  }

  /// The row of one part of the body, and under it its muscles when it is open.
  Widget _group(BuildContext context, String group, int sets, int most, List<MuscleSets> muscles) {
    // Nothing more to show where the one muscle is the part itself.
    final more = muscles.any((m) => m.muscle != group);
    final open = more && _open == group;
    final rows = Column(
      children: [
        _bar(
          context,
          group,
          sets,
          most,
          more: more ? open : null,
          onTap: more ? () => setState(() => _open = open ? null : group) : null,
        ),
        if (open)
          for (final m in muscles) _bar(context, capitalised(plainMuscle(m.muscle)), m.sets, most, fine: true),
      ],
    );
    final time = motion(context, 200);
    if (time == Duration.zero) return rows;
    return AnimatedSize(duration: time, curve: Curves.easeOut, alignment: Alignment.topCenter, child: rows);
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
    final label = Text(name, style: fine ? AppType.small.copyWith(color: c.dim) : AppType.weight(650, 16));
    final count = Text(plural(sets, 'set'), style: AppType.small.copyWith(color: c.dim));
    final bar = Container(
      height: fine ? 8 : 14,
      clipBehavior: Clip.antiAlias,
      decoration: ShapeDecoration(color: c.up2, shape: const SlantBorder(radius: 2)),
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: sets / most,
        heightFactor: 1,
        child: ColoredBox(color: c.ink),
      ),
    );
    final row = Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
      alignment: Alignment.center,
      child: isBigText(context)
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 4,
              children: [
                Wrap(alignment: WrapAlignment.spaceBetween, spacing: 16, children: [label, count]),
                bar,
              ],
            )
          : Row(
              spacing: 12,
              children: [
                SizedBox(width: 92, child: label),
                Expanded(child: bar),
                SizedBox(
                  width: 52,
                  child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: count),
                ),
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
