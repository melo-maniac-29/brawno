import 'package:fit_app/app.dart';
import 'package:fit_app/progress/graph.dart';
import 'package:fit_app/progress/series.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/number_field.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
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

/// The body weight log: what changed, its graph and every entry.
class BodyWeightPage extends StatefulWidget {
  const BodyWeightPage({super.key, this.now = DateTime.now});
  final DateTime Function() now;

  @override
  State<BodyWeightPage> createState() => _BodyWeightPageState();
}

class _BodyWeightPageState extends State<BodyWeightPage> {
  /// Months shown, 0 for all. Null until chosen.
  int? _range;

  Future<List<BodyWeight>> _load() => store.bodyWeights(fromMs: 0, toMs: _allTime);

  Future<void> _edit([BodyWeight? entry]) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _Entry(entry, now: widget.now),
    );
    if (changed == true) dataChanged.value++;
  }

  @override
  Widget build(BuildContext context) => SubPage(
    top: const PageTop(back: true, title: 'Body weight'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Loader(load: _load, builder: _body),
        ),
        Padding(padding: const EdgeInsets.fromLTRB(24, 8, 24, 16), child: MainButton('Add weight', _edit)),
      ],
    ),
  );

  Widget _body(BuildContext context, List<BodyWeight> all) {
    if (all.isEmpty) {
      return ListView(children: const [Say('Nothing logged yet. Add your weight to see it over time.')]);
    }
    final now = widget.now();
    final points = [for (final w in all) (ms: w.atMs, value: w.grams)];
    final range = _range ?? (points.last.ms >= rangeStart(3, now) ? 3 : 0);
    final shown = [
      for (final p in points)
        if (p.ms >= rangeStart(range, now)) p,
    ];
    final change = changeText(shown, weightText, now);
    final head = <Widget>[
      Say(
        change == null
            ? '${weightText(all.last.grams)}, ${relativeDay(dayOf(all.last.atMs), now, inText: true)}.'
            : '${weightText(all.last.grams)}, $change.',
      ),
      if (shown.isEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
          child: Text('Nothing in the last ${ranges[range]}.', style: TextStyle(color: context.colors.dim)),
        )
      else
        LineGraph(shown, name: 'Body weight', format: weightText, now: now, weight: true),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
        child: Segmented(ranges, range, (r) => setState(() => _range = r)),
      ),
    ];
    return ListView.builder(
      itemCount: head.length + all.length,
      itemBuilder: (context, i) {
        if (i < head.length) return head[i];
        final entry = all[all.length - 1 - (i - head.length)];
        return MergeSemantics(
          child: Ruled(
            onTap: () => _edit(entry),
            child: SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 16,
                children: [
                  Text(capitalised(relativeDay(dayOf(entry.atMs), now, inText: true))),
                  Text(weightText(entry.grams), style: const TextStyle(fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Adds one weight, or changes or deletes [entry]. Pops true when something changed.
class _Entry extends StatefulWidget {
  const _Entry(this.entry, {required this.now});
  final BodyWeight? entry;
  final DateTime Function() now;

  @override
  State<_Entry> createState() => _EntryState();
}

class _EntryState extends State<_Entry> {
  late int? _grams = widget.entry?.grams;
  late DateTime _at = widget.entry == null ? widget.now() : DateTime.fromMillisecondsSinceEpoch(widget.entry!.atMs);
  var _saving = false;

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

  Future<void> _save() {
    final entry = widget.entry;
    final at = _at.millisecondsSinceEpoch;
    return _end(
      () => entry == null
          ? store.addBodyWeight(grams: _grams!, atMs: at)
          : store.changeBodyWeight(
              weight: BodyWeight(id: entry.id, grams: _grams!, atMs: at),
            ),
    );
  }

  Future<void> _delete() async {
    final yes = await confirm(context, title: 'Delete this weight?', action: 'Delete', cancel: 'Keep it');
    if (yes) await _end(() => store.deleteBodyWeight(id: widget.entry!.id));
  }

  @override
  Widget build(BuildContext context) {
    final pounds = settings.value.pounds;
    final day = relativeDay(DateTime(_at.year, _at.month, _at.day), widget.now(), inText: true);
    return Padding(
      // Above the keyboard.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              Labelled(
                'Weight in ${weightUnit(pounds: pounds)}',
                child: NumberField(
                  value: _grams,
                  format: (g) => formatWeight(g, pounds: pounds),
                  parse: (t) => parseWeight(t, pounds: pounds),
                  onChanged: (g) => setState(() => _grams = g),
                  autofocus: widget.entry == null,
                  style: Theme.of(context).textTheme.headlineLarge,
                  decoration: const InputDecoration(),
                ),
              ),
              Align(alignment: Alignment.centerLeft, child: SlantButton('Day: $day', _day)),
              MainButton('Save', (_grams ?? 0) > 0 ? _save : null),
              if (widget.entry != null) SlantButton('Delete', _delete, wide: true),
            ],
          ),
        ),
      ),
    );
  }
}
