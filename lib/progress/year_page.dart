/// Your year: how often, as one mark for each workout, and the body of the last four weeks.
library;

import 'package:fit_app/app.dart';
import 'package:fit_app/progress/muscles_page.dart';
import 'package:fit_app/progress/year.dart';
import 'package:fit_app/progress/year_marks.dart';
import 'package:fit_app/share/load.dart';
import 'package:fit_app/share/share_page.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/team/company.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/painted_body.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/scene.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:material_ui/material_ui.dart';

typedef _Data = ({YearMarksData? year, List<PastYear> past, Map<String, double> red, List<(String, int)> most});

Future<_Data> _load(DateTime now) async {
  final days = await trainedDays(now);
  // The last four weeks, today included.
  final from = DateTime(now.year, now.month, now.day - 27).millisecondsSinceEpoch;
  final to = DateTime(now.year, now.month, now.day + 1).millisecondsSinceEpoch;
  final groups = <String, int>{};
  for (final m in await store.muscleSets(fromMs: from, toMs: to)) {
    groups[m.group] = (groups[m.group] ?? 0) + m.sets;
  }
  final most = [for (final e in groups.entries) (e.key, e.value)]..sort((a, b) => b.$2 - a.$2);
  return (
    year: YearMarksData.from(days, now),
    past: pastYears(days, now),
    red: await redBetween(from, to),
    most: most.take(3).toList(),
  );
}

/// "124 workouts": the number large, the word beside it on the same line.
class Counted extends StatelessWidget {
  const Counted(this.count, {super.key, required this.number, required this.word});
  final int count;
  final double number, word;

  @override
  Widget build(BuildContext context) {
    TextStyle at(double size) => AppType.question.copyWith(fontSize: size, letterSpacing: size * -0.045, height: 1);
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: '$count', style: at(number)),
            TextSpan(text: ' ${count == 1 ? 'workout' : 'workouts'}', style: at(word)),
          ],
        ),
        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
      ),
    );
  }
}

/// The year as it stands on You, under the month: the number and the marks, and a way to the page.
class YearBlock extends StatelessWidget {
  const YearBlock(this.year, {super.key, required this.onTap});
  final YearMarksData year;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    label: 'Your year. ${year.spoken}',
    onTap: onTap,
    excludeSemantics: true,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 14,
          children: [
            Row(
              spacing: 12,
              children: [
                Expanded(child: Counted(year.count, number: 34, word: 34)),
                Glyph(Glyphs.forward, size: 16, color: context.colors.dim),
              ],
            ),
            YearMarks(year.weeks, current: year.current, height: 64),
          ],
        ),
      ),
    ),
  );
}

class YearPage extends StatelessWidget {
  const YearPage({super.key, this.now = DateTime.now});
  final DateTime Function() now;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: UnderStatusBar(
      Skies.night.sky,
      child: SafeArea(
        top: false,
        child: Loader(
          header: const _Head(),
          load: () => _load(now()),
          builder: (context, data) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _Head(),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 16),
                  children: [
                    // Nothing is written on the stars: the words begin under the sky.
                    if (data.year case final year? when year.count > 0)
                      SizedBox(
                        height: MediaQuery.sizeOf(context).height < 600 ? 120 : 220,
                        child: Scene(Time.night, stars: year.count, child: const SizedBox.expand()),
                      ),
                    ..._body(context, data),
                  ],
                ),
              ),
              if (data.year case final year? when year.count > 0)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: BigButton(
                    'Share a picture',
                    () => openShare(
                      context,
                      () => sharedLastWeeks(now()),
                      company: () {
                        final end = now();
                        return mostOftenWith(
                          DateTime(end.year, end.month, end.day - 364),
                          DateTime(end.year, end.month, end.day + 1),
                        );
                      },
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );

  List<Widget> _body(BuildContext context, _Data data) {
    final year = data.year;
    final dim = context.colors.dim;
    Widget line(Widget child, [double above = 0]) =>
        Padding(padding: EdgeInsets.fromLTRB(24, above, 24, 0), child: child);
    if (year == null) {
      return [const PageTitle('Your year'), line(Text('Your first workout starts this page.', style: AppType.say))];
    }
    return [
      // After a year away only the earlier years are left to say.
      if (year.count == 0) const PageTitle('Your year'),
      if (year.count > 0) ...[
        line(
          Semantics(
            container: true,
            header: true,
            excludeSemantics: true,
            label: '${plural(year.count, 'workout')}, ${year.since(now())}',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Counted(year.count, number: 96, word: 34),
                Text(year.since(now()), style: AppType.say),
                Text('One star for each workout.', style: AppType.text.copyWith(color: dim)),
              ],
            ),
          ),
          8,
        ),
        line(
          Semantics(
            container: true,
            label: year.spoken,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 4,
              children: [
                YearMarks(year.weeks, current: year.current, height: 88),
                MarkLabels(year, marksHeight: 88, few: isBigText(context)),
              ],
            ),
          ),
          24,
        ),
      ],
      if (data.past.isNotEmpty) ...[
        const SectionTitle('Year by year'),
        for (final past in data.past) line(_past(context, past), 8),
      ],
      if (data.red.isNotEmpty) ...[
        const SectionTitle('The last 4 weeks'),
        line(
          // The rows below say in words what the two show.
          Row(
            spacing: 8,
            children: [
              for (final back in [false, true])
                PaintedBody(data.red, female: settings.value.femaleBody, back: back, height: 236),
            ],
          ),
        ),
        const SizedBox(height: 8),
        for (final (group, sets) in data.most)
          ValueRow(
            group,
            value: plural(sets, 'set'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MusclesPage(now: now))),
          ),
      ],
    ];
  }

  /// "2025", its marks and its number.
  Widget _past(BuildContext context, PastYear past) {
    final name = Text('${past.year}', style: AppType.weight(650, 16));
    final count = Text('${past.count}', style: AppType.text.copyWith(color: context.colors.dim));
    final marks = YearMarks(past.weeks, current: -1, height: 26);
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: '${past.year}, ${plural(past.count, 'workout')}',
      child: isBigText(context)
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 4,
              children: [
                Wrap(alignment: WrapAlignment.spaceBetween, spacing: 16, children: [name, count]),
                marks,
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              spacing: 12,
              children: [
                SizedBox(width: 44, child: name),
                Expanded(child: marks),
                SizedBox(
                  width: 34,
                  child: Text(
                    '${past.count}',
                    textAlign: TextAlign.right,
                    softWrap: false,
                    style: AppType.text.copyWith(color: context.colors.dim),
                  ),
                ),
              ],
            ),
    );
  }
}

/// The way back, on the night of the sky below it.
class _Head extends StatelessWidget {
  const _Head();

  @override
  Widget build(BuildContext context) => Theme(
    data: AppTheme.dark,
    child: ColoredBox(color: Skies.night.sky, child: const PageHead()),
  );
}
