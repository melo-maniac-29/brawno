import 'dart:math';

import 'package:fit_app/app.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/progress/graph.dart';
import 'package:fit_app/progress/series.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/workout/number_pad.dart';
import 'package:material_ui/material_ui.dart';

/// Past the latest instant the core accepts.
const _allTime = 8640000000000001;

/// The entries since [from], or all of them when there are none that new. Oldest first.
Future<List<BodyWeight>> latestWeights(int from) async {
  final recent = await store.bodyWeights(fromMs: from, toMs: _allTime);
  return recent.isNotEmpty ? recent : store.bodyWeights(fromMs: 0, toMs: _allTime);
}

Future<void> openBodyWeight(BuildContext context, {DateTime Function() now = DateTime.now}) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => BodyWeightPage(now: now)));

/// The body weight log: the latest, what changed, its graph and every entry.
class BodyWeightPage extends StatefulWidget {
  const BodyWeightPage({super.key, this.now = DateTime.now});
  final DateTime Function() now;

  @override
  State<BodyWeightPage> createState() => _BodyWeightPageState();
}

class _BodyWeightPageState extends State<BodyWeightPage> {
  /// Months shown, 0 for all. Null until chosen.
  int? _range;

  /// The latest weight, which the pad begins with.
  int? _last;

  Future<({List<BodyWeight> all, List<_Beside> beside})> _load() async {
    final all = await store.bodyWeights(fromMs: 0, toMs: _allTime);
    _last = all.lastOrNull?.grams;
    return (all: all, beside: await _liftsBeside(all, widget.now()));
  }

  Future<void> _edit([BodyWeight? entry]) async {
    final changed = await openSheet<bool>(context, (_) => _Entry(entry, last: _last, now: widget.now));
    if (changed == true) dataChanged.value++;
  }

  @override
  Widget build(BuildContext context) => SubPage(
    top: const PageHead(),
    foot: BigButton('Add today\u2019s weight', _edit),
    child: Loader(load: _load, builder: _body),
  );

  Widget _body(BuildContext context, ({List<BodyWeight> all, List<_Beside> beside}) data) {
    final all = data.all;
    const title = PageTitle('Body weight');
    Widget words(String text, TextStyle style, [double above = 0]) => Padding(
      padding: EdgeInsets.fromLTRB(24, above, 24, 8),
      child: Text(bound(text), style: style),
    );
    if (all.isEmpty) {
      return ListView(children: [title, words('Write it down now and then. You see how it changes.', AppType.say)]);
    }
    final now = widget.now();
    final c = context.colors;
    final points = [for (final w in all) (ms: w.atMs, value: w.grams)];
    final range = _range ?? (points.last.ms >= rangeStart(3, now) ? 3 : 0);
    final shown = [
      for (final p in points)
        if (p.ms >= rangeStart(range, now)) p,
    ];
    final pounds = settings.value.pounds;
    final number = formatWeight(all.last.grams, pounds: pounds);
    final day = capitalised(relativeDay(dayOf(all.last.atMs), now, inText: true));
    final change = changeText(shown, weightText, now);
    final head = <Widget>[
      title,
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
        child: Semantics(
          label: weightText(all.last.grams),
          excludeSemantics: true,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: 8,
            children: [
              // The largest number of the page, smaller only where it would not fit.
              Flexible(child: Headline(number, AppType.number(2).copyWith(fontSize: isBigText(context) ? 72 : 96))),
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  weightUnit(pounds: pounds),
                  style: AppType.weight(600, 18).copyWith(color: c.dim),
                ),
              ),
            ],
          ),
        ),
      ),
      words(change == null ? '$day.' : '$day. ${capitalised(change)}.', AppType.text),
      if (shown.isEmpty)
        words('Nothing in the last ${ranges[range]}.', AppType.text.copyWith(color: c.dim))
      else
        LineGraph(
          shown,
          name: 'Body weight',
          format: weightText,
          now: now,
          weight: true,
          step: settings.value.pounds ? gramsPerPound.round() : 1000,
        ),
      if (data.beside.where((b) => b.range == range).firstOrNull case final lift?) words(lift.said, AppType.text, 12),
      RangeWords(range, (r) => setState(() => _range = r)),
      const SizedBox(height: 8),
    ];
    return ListView.builder(
      itemCount: head.length + all.length,
      itemBuilder: (context, i) {
        if (i < head.length) return head[i];
        final entry = all[all.length - 1 - (i - head.length)];
        return ValueRow(
          capitalised(relativeDay(dayOf(entry.atMs), now, inText: true)),
          value: weightText(entry.grams),
          onTap: () => _edit(entry),
        );
      },
    );
  }
}

typedef _Beside = ({int range, String said});

/// For each range with three weights over four weeks: a lift done four times in the same weeks that
/// went up, said beside the weight. Two facts, and no word about why.
Future<List<_Beside>> _liftsBeside(List<BodyWeight> all, DateTime now) async {
  final found = <_Beside>[];
  for (final range in ranges.keys) {
    final shown = [
      for (final w in all)
        if (w.atMs >= rangeStart(range, now)) w,
    ];
    if (shown.length < 3 || daysBetween(shown.first.atMs, shown.last.atMs) < 28) continue;
    final from = dayOf(shown.first.atMs).millisecondsSinceEpoch;
    for (final done in await store.mostDone(fromMs: from, limit: 8)) {
      final e = done.exercise;
      if (e.kind != Kind.weightReps) continue;
      final points = [
        for (final p in series(await store.exerciseProgress(id: e.id, fromMs: from), Measure.weight))
          if (daysBetween(p.ms, shown.last.atMs) >= 0) p,
      ];
      if (points.length < 4) continue;
      int best(Iterable<Point> of) => of.map((p) => p.value).reduce(max);
      final late = points.where((p) => daysBetween(p.ms, points.last.ms) < 14);
      final early = points.where((p) => daysBetween(points.first.ms, p.ms) < 14);
      final then = best(early), latest = best(late);
      if (daysBetween(points.first.ms, points.last.ms) < 14 || latest <= then) continue;
      final pounds = settings.value.pounds;
      found.add((
        range: range,
        said:
            'In the same weeks: ${midway(e.name)} from ${formatWeight(then, pounds: pounds)} to '
            '${weightText(latest)}.',
      ));
      break;
    }
  }
  return found;
}

/// Adds one weight, or changes or deletes [entry]. Pops true when something changed.
class _Entry extends StatefulWidget {
  const _Entry(this.entry, {required this.last, required this.now});
  final BodyWeight? entry;

  /// The latest weight, shown until one types.
  final int? last;
  final DateTime Function() now;

  @override
  State<_Entry> createState() => _EntryState();
}

class _EntryState extends State<_Entry> {
  var _typed = '';
  String? _error;
  late DateTime _at = widget.entry == null ? widget.now() : DateTime.fromMillisecondsSinceEpoch(widget.entry!.atMs);
  var _saving = false;

  int? get _old => widget.entry?.grams ?? widget.last;

  void _press(String key) => setState(() {
    _error = null;
    if (key == '⌫') {
      if (_typed.isNotEmpty) _typed = _typed.substring(0, _typed.length - 1);
    } else if (_typed.length < 7) {
      _typed += key;
    }
  });

  Future<void> _day() async {
    final today = widget.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _at.isAfter(today) ? today : _at,
      firstDate: DateTime(1970),
      lastDate: today,
    );
    if (picked == null || !mounted) return;
    setState(() => _at = DateTime(picked.year, picked.month, picked.day, _at.hour, _at.minute, _at.second));
  }

  Future<void> _end(Future<Object?> Function() change) async {
    if (_saving) return;
    _saving = true;
    final done = await attempt(context, () async => change());
    _saving = false;
    if (done && mounted) Navigator.pop(context, true);
  }

  Future<void> _save() async {
    final pounds = settings.value.pounds;
    final grams = _typed.isEmpty ? _old : parseWeight(_typed, pounds: pounds);
    if (grams == null || grams <= 0) {
      setState(() => _error = 'Enter a weight in ${weightUnit(pounds: pounds)}.');
      return;
    }
    final entry = widget.entry;
    final at = _at.millisecondsSinceEpoch;
    await _end(
      () => entry == null
          ? store.addBodyWeight(grams: grams, atMs: at)
          : store.changeBodyWeight(
              weight: BodyWeight(id: entry.id, grams: grams, atMs: at),
            ),
    );
  }

  Future<void> _delete() async {
    final yes = await confirm(context, title: 'Delete this weight?', action: 'Delete', cancel: 'Keep it');
    if (yes) await _end(() => store.deleteBodyWeight(id: widget.entry!.id));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final pounds = settings.value.pounds;
    final unit = weightUnit(pounds: pounds);
    final old = _old;
    final number = _typed.isNotEmpty
        ? _typed
        : old == null
        ? '0'
        : formatWeight(old, pounds: pounds);
    final point = decimalPoint(context);
    final rows = [
      ['1', '2', '3', '⌫'],
      ['4', '5', '6', point],
      ['7', '8', '9', ''],
      ['', '0', 'OK'],
    ];
    String? says(String key) => switch (key) {
      '⌫' => 'Delete a digit',
      '.' => 'Point',
      ',' => 'Comma',
      _ => null,
    };
    final ready = _typed.isNotEmpty || old != null;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.4,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Body weight', style: AppType.text.copyWith(color: c.dim)),
            const SizedBox(height: 4),
            Semantics(
              container: true,
              liveRegion: true,
              label: '$number $unit',
              excludeSemantics: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                spacing: 8,
                children: [
                  Flexible(
                    child: Headline(
                      number,
                      AppType.number(
                        number.length,
                        large: isBigText(context),
                      ).copyWith(color: _typed.isEmpty ? c.dim : null),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(unit, style: AppType.weight(600, 18).copyWith(color: c.dim)),
                  ),
                ],
              ),
            ),
            if (_error != null) Semantics(liveRegion: true, child: Text(_error!, style: AppType.text)),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 32,
              children: [
                QuietAction(
                  capitalised(relativeDay(DateTime(_at.year, _at.month, _at.day), widget.now(), inText: true)),
                  _day,
                ),
                if (widget.entry != null) QuietAction('Delete', _delete),
              ],
            ),
            const SizedBox(height: 8),
            for (final row in rows) ...[
              Row(
                spacing: 8,
                children: [
                  for (final key in row)
                    Expanded(
                      // OK is two keys wide.
                      flex: key == 'OK' ? 2 : 1,
                      child: PadKey(key, key == 'OK' ? (ready ? _save : null) : () => _press(key), says: says(key)),
                    ),
                ],
              ),
              const SizedBox(height: 8),
            ],
          ],
        ),
      ),
    );
  }
}
