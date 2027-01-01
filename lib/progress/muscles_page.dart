/// What you train: a row of dots for each part of the body, one for each set, against the plan.
library;

import 'dart:math';

import 'package:fit_app/progress/graph.dart' show GraphStyle;
import 'package:fit_app/library/exercise_browser.dart' show groupName, muscleGroups;
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/progress/series.dart' show bound;
import 'package:fit_app/progress/underlined.dart';
import 'package:fit_app/week/week.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show Int64List;
import 'package:material_ui/material_ui.dart';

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

/// "Not much for legs yet.", and "Friday is Legs and glutes." where a day will train it.
(String, String?) lowText(LowGroup low, DateTime now) {
  final said = 'Not much for ${low.group.toLowerCase()} yet.';
  final day = low.day;
  if (day == null) return (said, null);
  final week = weekStart(now);
  final date = DateTime(week.year, week.month, week.day + day);
  // Within this week a day is named alone.
  final name = date == DateTime(now.year, now.month, now.day) ? 'Today' : weekdayNames[date.weekday - 1];
  return (said, '$name is ${low.routine}.');
}

/// What a page of rows is counted over.
enum Span { week, fourWeeks, month }

/// Sets for each part of the body over [span], the plan of this week, and for a week without one the
/// average of the last four.
typedef Parts = ({
  List<ExerciseSets> sets,
  Map<String, int> done,
  Map<String, int> planned,
  Map<String, int> usual,

  /// Sets of the last four weeks, not averaged; empty where too little was done to say anything.
  Map<String, int> four,
  LowGroup? low,

  /// Workouts of the last four weeks.
  int recent,
});

/// Sets for each part, divided by [weeks] where they are an average. One set in four weeks is not
/// none a week.
Map<String, int> byGroup(List<ExerciseSets> sets, [double weeks = 1]) {
  final found = <String, int>{};
  for (final s in sets) {
    found[s.group] = (found[s.group] ?? 0) + s.sets;
  }
  return {for (final MapEntry(:key, :value) in found.entries) key: max(1, (value / weeks).round())};
}

Future<Parts> loadParts(DateTime now, [Span span = Span.week]) async {
  final monday = weekStart(now);
  DateTime day(int from) => DateTime(monday.year, monday.month, monday.day + from);
  final days = [for (var i = 0; i <= 7; i++) day(i).millisecondsSinceEpoch];
  final end = DateTime(now.year, now.month, now.day + 1).millisecondsSinceEpoch;
  final four = DateTime(now.year, now.month, now.day - 27).millisecondsSinceEpoch;
  final (from, to, weeks) = switch (span) {
    Span.week => (days.first, days.last, 1.0),
    Span.fourWeeks => (four, end, 4.0),
    Span.month => (DateTime(now.year, now.month).millisecondsSinceEpoch, end, 1.0),
  };
  final dates = [for (var i = 0; i < 7; i++) dateText(day(i))];
  final starts = Int64List.fromList(days);
  final today = now.weekday - DateTime.monday;
  final week = span == Span.week;
  final planned = week ? await store.plannedSets(dayStartsMs: starts, dates: dates, today: today) : const <GroupSets>[];
  final sets = await store.exerciseSets(fromMs: from, toMs: to);
  final recent = week ? (await store.totals(fromMs: four, toMs: end)).workouts.toInt() : 0;
  final lately = week && planned.isEmpty && recent >= 6
      ? await store.exerciseSets(fromMs: four, toMs: end)
      : const <ExerciseSets>[];
  // A usual week needs three weeks behind it, or the average is made up.
  final older = DateTime(now.year, now.month, now.day - 20).millisecondsSinceEpoch;
  final usual = lately.isNotEmpty && (await store.totals(fromMs: 0, toMs: older)).workouts.toInt() > 0;
  return (
    sets: sets,
    done: byGroup(sets, weeks),
    planned: {for (final g in planned) g.group: g.sets.toInt()},
    usual: usual ? byGroup(lately, 4) : <String, int>{},
    four: byGroup(lately),
    low: week ? await store.lowGroup(dayStartsMs: starts, dates: dates, today: today) : null,
    recent: recent,
  );
}

/// The one sentence over the rows, or null where nothing is true to say.
String? partsSays(Parts parts, DateTime now) {
  final low = parts.low;
  if (low != null) {
    final day = low.day;
    final has = day == null ? '' : ' ${day == now.weekday - 1 ? 'Today' : weekdayNames[day]}\u2019s workout has them.';
    return 'Not much for ${groupName(low.group).toLowerCase()} yet this week.$has';
  }
  if (parts.planned.isNotEmpty) {
    final all = parts.planned.entries.every((e) => (parts.done[e.key] ?? 0) >= e.value);
    return all ? 'Every part of your plan has had its share this week.' : null;
  }
  return fourWeeksSays(parts.four);
}

/// What the last four weeks had: every part that had nothing, or else the most and the least, each
/// only where one part alone has it.
String? fourWeeksSays(Map<String, int> sets) {
  final of = {for (final g in muscleGroups) g: sets[g] ?? 0};
  String name(String group) => groupName(group).toLowerCase();
  final none = [
    for (final g in muscleGroups)
      if (of[g] == 0) name(g),
  ];
  // No strength work at all: there is nothing to set one part against another.
  if (none.length == of.length) return null;
  if (none.isNotEmpty) {
    final all = none.length == 1 ? none.single : '${none.sublist(0, none.length - 1).join(', ')} or ${none.last}';
    return 'Nothing for $all in the last 4 weeks.';
  }
  String? alone(int value) {
    final found = muscleGroups.where((g) => of[g] == value);
    return found.length == 1 ? name(found.single) : null;
  }

  final most = alone(of.values.reduce(max)), least = alone(of.values.reduce(min));
  return switch ((most, least)) {
    (null, null) => null,
    (final most?, null) => 'Most for $most in the last 4 weeks.',
    (null, final least?) => 'Least for $least in the last 4 weeks.',
    (final most?, final least?) => 'Most for $most, least for $least, in the last 4 weeks.',
  };
}

/// A line for each part of the body: sets done in ink, of what the plan has for the week, or else of
/// the most any part had. A small mark is what a week usually has.
class PartRows extends StatelessWidget {
  const PartRows(this.done, {super.key, this.planned = const {}, this.usual = const {}, this.onTap, this.under});
  final Map<String, int> done, planned, usual;
  final void Function(String group)? onTap;

  /// What stands under the row of a group.
  final Widget? Function(String group)? under;

  @override
  Widget build(BuildContext context) {
    final most = [...done.values, ...usual.values, 1].reduce(max);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final group in muscleGroups) ...[
          _row(context, group, most, first: group == muscleGroups.first),
          ?under?.call(group),
        ],
      ],
    );
  }

  /// The [first] row says what its numbers count.
  Widget _row(BuildContext context, String group, int most, {required bool first}) {
    final c = context.colors;
    final count = done[group] ?? 0;
    final plan = planned[group];
    final mark = usual[group] ?? 0;
    final name = groupName(group);
    final number = plan == null ? plural(count, 'set') : '$count of $plan${first ? ' sets' : ''}';
    final says = plan == null
        ? '$name: ${plural(count, 'set')}${mark > 0 ? ', usually $mark a week' : ''}.'
        : '$name: $count ${count == 1 ? 'set' : 'sets'} of $plan.';
    final of = plan ?? most;
    double part(int n) => of == 0 ? 0 : min(1, n / of);
    final bar = SizedBox(
      height: 12,
      child: LayoutBuilder(
        builder: (context, size) => Stack(
          alignment: Alignment.centerLeft,
          children: [
            Container(height: 3, color: c.line),
            Container(height: 3, width: size.maxWidth * part(count), color: GraphStyle.mark(c)),
            if (mark > 0)
              Positioned(
                left: (size.maxWidth - 2) * part(mark),
                child: Container(width: 2, height: 12, color: c.ink),
              ),
          ],
        ),
      ),
    );
    final label = Text(name, style: AppType.text);
    final value = Text(
      bound(number),
      textAlign: TextAlign.end,
      style: AppType.small.copyWith(color: c.dim),
    );
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
        child: isBigText(context)
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 6,
                children: [
                  Wrap(alignment: WrapAlignment.spaceBetween, spacing: 16, children: [label, value]),
                  bar,
                ],
              )
            : Row(
                spacing: 12,
                children: [
                  SizedBox(width: 88, child: label),
                  Expanded(child: bar),
                  SizedBox(width: planned.isEmpty ? 56 : 84, child: value),
                ],
              ),
      ),
    );
    final tap = onTap == null ? null : () => onTap!(group);
    return Semantics(
      container: true,
      excludeSemantics: true,
      button: tap != null,
      onTap: tap,
      label: says,
      child: tap == null ? row : InkWell(onTap: tap, child: row),
    );
  }
}

/// The part of You that answers what is left out. A row opens its muscles.
class BodyPartsPart extends StatelessWidget {
  const BodyPartsPart({super.key, this.now = DateTime.now});
  final DateTime Function() now;

  @override
  Widget build(BuildContext context) => Loader(
    part: true,
    load: () => loadParts(now()),
    builder: (context, parts) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('What you train'),
        if (partsSays(parts, now()) case final said?)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(said, style: AppType.say),
          ),
        if (parts.usual.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              'This week. The small line is a usual week.',
              style: AppType.small.copyWith(color: context.colors.dim),
            ),
          ),
        PartRows(
          parts.done,
          planned: parts.planned,
          usual: parts.usual,
          onTap: (group) => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => MusclesPage(now: now, open: group),
            ),
          ),
        ),
      ],
    ),
  );
}

class MusclesPage extends StatefulWidget {
  const MusclesPage({super.key, this.now = DateTime.now, this.open});
  final DateTime Function() now;

  /// The part of the body whose muscles are shown at first.
  final String? open;

  @override
  State<MusclesPage> createState() => _MusclesPageState();
}

class _MusclesPageState extends State<MusclesPage> {
  late String? _open = widget.open;
  var _span = Span.week;

  @override
  Widget build(BuildContext context) => SubPage(
    top: const PageHead(),
    child: Loader(of: _span, load: () => loadParts(widget.now(), _span), builder: _body),
  );

  Widget _body(BuildContext context, Parts parts) {
    final c = context.colors;
    final small = AppType.small.copyWith(color: c.dim);
    Widget line(Widget child, double above) => Padding(padding: EdgeInsets.fromLTRB(24, above, 24, 0), child: child);
    final said = _span == Span.week ? partsSays(parts, widget.now()) : null;
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        // With a plan the page says the sum of it, as the rows say each part.
        if (_span == Span.week && parts.planned.isNotEmpty) ...[
          line(Text('What you train, this week', style: AppType.say.copyWith(color: c.dim)), 12),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 12),
            child: Headline(_ofPlan(parts), AppType.question, header: true),
          ),
        ] else
          const PageTitle('What you train'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: UnderWords(
            const {Span.week: 'This week', Span.fourWeeks: '4 weeks', Span.month: 'This month'},
            _span,
            (span) => setState(() => _span = span),
          ),
        ),
        if (_span == Span.fourWeeks) line(Text('An average week.', style: small), 8),
        if (said != null) line(Text(said, style: AppType.say), 12),
        const SizedBox(height: 8),
        PartRows(
          parts.done,
          planned: parts.planned,
          usual: parts.usual,
          onTap: (group) => setState(() => _open = _open == group ? null : group),
          under: (group) => _open == group ? _muscles(context, parts, group) : null,
        ),
        line(
          Text(
            [
              if (_span == Span.fourWeeks) 'An average week of the last 4.',
              'Each set counts for the main muscle of its exercise.',
              if (parts.planned.isNotEmpty) 'Sets done, against what your plan has for the week.',
              if (parts.usual.isNotEmpty) 'The small line is a usual week of the last 4.',
            ].join(' '),
            style: small,
          ),
          12,
        ),
      ],
    );
  }

  /// "24 of the 45 sets in your plan." A part done past its plan counts no more than the plan.
  static String _ofPlan(Parts parts) {
    final planned = parts.planned.values.fold(0, (a, b) => a + b);
    final done = parts.planned.entries.fold(0, (a, e) => a + min(e.value, parts.done[e.key] ?? 0));
    return bound('$done of the $planned sets in your plan.');
  }

  /// The single muscles of a part and the exercises that trained them.
  Widget _muscles(BuildContext context, Parts parts, String group) {
    final muscles = <String, List<ExerciseSets>>{};
    for (final s in parts.sets) {
      if (s.group == group) muscles.putIfAbsent(s.muscle, () => []).add(s);
    }
    final dim = AppType.small.copyWith(color: context.colors.dim);
    return Padding(
      padding: const EdgeInsets.fromLTRB(40, 0, 24, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          // A whole of the four weeks, as the lines under are.
          if (muscles.isEmpty) Text('Nothing for them in this time.', style: dim),
          for (final MapEntry(key: muscle, value: of) in muscles.entries)
            MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${capitalised(plainMuscle(muscle))}, ${plural(of.fold(0, (n, s) => n + s.sets.toInt()), 'set')}'
                    '${_span == Span.fourWeeks ? ' in all' : ''}',
                    style: AppType.weight(600, 16),
                  ),
                  Text([for (final s in of) s.name].join(', '), style: dim),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
