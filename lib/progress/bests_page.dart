/// "What were my best days?": every best, newest first, by month.
library;

import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_browser.dart' show groupName, muscleGroups;
import 'package:fit_app/progress/history_page.dart';
import 'package:fit_app/progress/series.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/progress/underlined.dart';
import 'package:material_ui/material_ui.dart';

/// Past the latest instant the core accepts.
const _allTime = 8640000000000001;

Future<void> openBests(BuildContext context, {DateTime Function() now = DateTime.now}) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => BestsPage(now: now)));

/// "47.5 kg" and "your heaviest".
(String, String) bestSays(DayBest best) {
  final e = best.exercise;
  final units = settings.value;
  final v = best.set_;
  final plus = e.kind == Kind.bodyweightAdded ? '+' : '';
  String whole() => setText(e.kind, v, pounds: units.pounds, miles: units.miles, carry: isLoadedCarry(e));
  return switch (best.kind) {
    RecordKind.heaviestWeight => ('$plus${weightText(best.value)}', 'your heaviest'),
    RecordKind.leastAssistance => ('${weightText(best.value)} help', 'your least help'),
    RecordKind.mostReps => (plural(best.value, 'time'), 'your most times'),
    RecordKind.longestDuration => (formatSeconds(best.value), 'your longest'),
    RecordKind.longestDistance => (whole(), 'your furthest'),
    RecordKind.oneRepMax => (whole(), 'your best weight and times together'),
    RecordKind.setVolume => (whole(), 'your most in one set'),
  };
}

/// One best: the day of the month, the exercise, and what it reached.
class BestRow extends StatelessWidget {
  const BestRow(this.best, {super.key, required this.now});
  final DayBest best;
  final DateTime Function() now;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final dim = AppType.small.copyWith(color: c.dim);
    final (value, kind) = bestSays(best);
    final day = dayOf(best.startedMs);
    final date = '${day.day} ${monthName(day, now())}';
    void open() => openExerciseHistory(context, best.exercise.id, now: now);
    return Semantics(
      container: true,
      button: true,
      excludeSemantics: true,
      onTap: open,
      label: '$date. ${best.exercise.name}, $value, $kind.',
      child: InkWell(
        onTap: open,
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          margin: const EdgeInsets.symmetric(horizontal: 24),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: c.line)),
          ),
          child: Row(
            spacing: 12,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 28),
                child: Text('${day.day}', style: dim),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(best.exercise.name, style: AppType.list),
                    Text(bound('$value, $kind'), style: dim),
                  ],
                ),
              ),
              Glyph(Glyphs.forward, size: 16, color: c.dim),
            ],
          ),
        ),
      ),
    );
  }
}

class BestsPage extends StatefulWidget {
  const BestsPage({super.key, this.now = DateTime.now});
  final DateTime Function() now;

  @override
  State<BestsPage> createState() => _BestsPageState();
}

class _BestsPageState extends State<BestsPage> {
  /// A part of the body, or empty for all.
  var _group = '';

  @override
  Widget build(BuildContext context) => SubPage(
    top: const PageHead(),
    child: Loader(
      load: () => store.bests(fromMs: 0, toMs: _allTime),
      builder: _body,
    ),
  );

  Widget _body(BuildContext context, List<DayBest> all) {
    final now = widget.now();
    final dim = AppType.text.copyWith(color: context.colors.dim);
    final shown = [
      for (final b in all)
        if (_group.isEmpty || b.group == _group) b,
    ];
    // A month's name stands before its first best.
    final rows = <Object>[];
    String? month;
    for (final b in shown) {
      final of = monthName(dayOf(b.startedMs), now);
      if (of != month) rows.add(month = of);
      rows.add(b);
    }
    Widget said(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
      child: Text(text, style: AppType.say),
    );
    final head = <Widget>[
      const PageTitle('Your bests'),
      if (all.isEmpty)
        said('Your bests come from the second time you do an exercise.')
      else ...[
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: UnderWords(
            {'': 'All', for (final g in muscleGroups) g: groupName(g)},
            _group,
            (g) => setState(() => _group = g),
          ),
        ),
        if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
            child: Text('No bests for ${groupName(_group).toLowerCase()} yet.', style: dim),
          ),
      ],
    ];
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: head.length + rows.length,
      itemBuilder: (_, i) {
        if (i < head.length) return head[i];
        final row = rows[i - head.length];
        return row is DayBest ? BestRow(row, now: widget.now) : SectionTitle(row as String);
      },
    );
  }
}
