/// Your year: how often, as one dot for each workout, and the body of the last four weeks.
library;

import 'package:fit_app/progress/muscles_page.dart';
import 'package:fit_app/progress/year.dart';
import 'package:fit_app/progress/year_marks.dart';
import 'package:fit_app/share/load.dart';
import 'package:fit_app/share/share_page.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/team/company.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:material_ui/material_ui.dart';

typedef _Data = ({YearMarksData? year, List<PastYear> past, List<(String, int)> most});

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
  return (year: YearMarksData.from(days, now), past: pastYears(days, now), most: most.take(3).toList());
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

class YearPage extends StatelessWidget {
  const YearPage({super.key, this.now = DateTime.now});
  final DateTime Function() now;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Loader(
        header: const PageHead(),
        load: () => _load(now()),
        builder: (context, data) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const PageHead(),
            Expanded(
              child: ListView(padding: const EdgeInsets.only(bottom: 16), children: _body(context, data)),
            ),
            if (data.year case final year? when year.count > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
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
                Text('One bar for each week, higher with more workouts.', style: AppType.text.copyWith(color: dim)),
              ],
            ),
          ),
          8,
        ),
        line(
          Semantics(
            container: true,
            label: year.spoken,
            child: YearMarks(year.weeks, current: year.current, height: 120),
          ),
          24,
        ),
        line(MarkLabels(year, marksHeight: 120)),
      ],
      if (data.past.isNotEmpty) ...[
        const SectionTitle('Year by year'),
        for (final past in data.past) line(_past(context, past), 16),
      ],
      if (data.most.isNotEmpty) ...[
        const SectionTitle('The last 4 weeks'),
        for (final (group, sets) in data.most)
          ValueRow(
            group,
            value: plural(sets, 'set'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MusclesPage(now: now))),
          ),
      ],
    ];
  }

  /// "2025", its number and its weeks.
  Widget _past(BuildContext context, PastYear past) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: [
      MergeSemantics(
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 16,
          children: [
            Text('${past.year}', style: AppType.weight(600, 19)),
            Text(plural(past.count, 'workout'), style: AppType.text.copyWith(color: context.colors.dim)),
          ],
        ),
      ),
      ExcludeSemantics(child: YearMarks(past.weeks, current: past.weeks.length - 1, height: 40)),
    ],
  );
}
