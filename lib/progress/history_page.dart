import 'package:fit_app/app.dart';
import 'package:fit_app/progress/graph.dart';
import 'package:fit_app/progress/series.dart';
import 'package:fit_app/progress/source.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/you/past_workout_page.dart';
import 'package:material_ui/material_ui.dart';

const _page = 20;

/// One exercise over time: what changed, its graph, the best of it and every past session.
Future<void> openExerciseHistory(BuildContext context, String id, {DateTime Function() now = DateTime.now}) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ExerciseHistoryPage(id, now: now)));

typedef _Data = ({
  Exercise exercise,
  List<ProgressPoint> progress,
  List<ExerciseRecord> records,
  List<ExerciseSession> latest,
});

class ExerciseHistoryPage extends StatefulWidget {
  const ExerciseHistoryPage(this.id, {super.key, this.now = DateTime.now, this.source = const Source()});
  final String id;
  final Source source;
  final DateTime Function() now;

  @override
  State<ExerciseHistoryPage> createState() => _ExerciseHistoryPageState();
}

class _ExerciseHistoryPageState extends State<ExerciseHistoryPage> {
  /// Months shown, 0 for all. Null until chosen.
  int? _range;
  Measure? _measure;

  /// Sessions older than the first page.
  var _older = <ExerciseSession>[];
  var _end = false;
  var _fetching = false;
  var _generation = 0;

  Future<_Data> _load() async {
    final exercise = widget.source.exercise(widget.id);
    final progress = widget.source.progress(widget.id);
    final records = widget.source.records(widget.id);
    final latest = widget.source.history(widget.id, limit: _page);
    final data = (exercise: await exercise, progress: await progress, records: await records, latest: await latest);
    _generation++;
    _older = [];
    _fetching = false;
    _end = data.latest.length < _page;
    return data;
  }

  Future<void> _more(ExerciseSession last) async {
    if (_fetching || _end) return;
    _fetching = true;
    final generation = _generation;
    try {
      final found = await widget.source.history(
        widget.id,
        beforeMs: last.startedMs,
        beforeId: last.workoutId,
        limit: _page,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _older = [..._older, ...found];
        _end = found.length < _page;
        _fetching = false;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      _fetching = false;
      showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    const back = PageTop(back: true);
    return Scaffold(
      body: SafeArea(
        child: Loader(
          header: back,
          load: _load,
          builder: (context, data) => Column(
            children: [
              back,
              Expanded(child: _body(context, data)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, _Data data) {
    final e = data.exercise;
    if (data.latest.isEmpty) {
      final said = widget.source.own ? 'You have not done ${e.name} yet.' : '${e.name} has not been done yet.';
      return ListView(children: [Say(said)]);
    }

    final now = widget.now();
    final dim = TextStyle(color: context.colors.dim);
    final measures = measuresFor(e, data.progress);
    final measure = measures.contains(_measure) ? _measure! : measures.firstOrNull;
    final recent = data.progress.any((p) => p.startedMs >= rangeStart(3, now));
    final range = _range ?? (recent ? 3 : 0);
    final shown = [
      for (final p in data.progress)
        if (p.startedMs >= rangeStart(range, now)) p,
    ];
    final points = measure == null ? const <Point>[] : series(shown, measure);
    final sessions = [...data.latest, ..._older];

    final top = <Widget>[
      Say(_sentence(e, measures.firstOrNull, shown, data.latest.first, now)),
      if (measure != null) ...[
        if (points.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: Text(
              range == 0 ? 'Nothing to draw yet.' : 'Nothing to draw in the last ${ranges[range]}.',
              style: dim,
            ),
          )
        else
          LineGraph(
            points,
            name: measureName(measure, e.kind),
            format: (n) => measureText(measure, e, n),
            now: now,
            lowerIsBetter: lowerIsBetter(measure, e.kind),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              if (measures.length > 1)
                Segmented(
                  {for (final m in measures) m: measureName(m, e.kind)},
                  measure,
                  (m) => setState(() => _measure = m),
                ),
              Segmented(ranges, range, (r) => setState(() => _range = r)),
            ],
          ),
        ),
      ],
      if (data.records.isNotEmpty) ...[
        const SectionTitle('Your best'),
        for (final record in data.records) _best(context, e, record, now),
      ],
      const SectionTitle('Recent'),
    ];

    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: top.length + sessions.length,
      // Not the list's own context: rows that ask it for colours miss a change of theme.
      itemBuilder: (_, i) {
        if (i < top.length) return top[i];
        final at = i - top.length;
        if (at == sessions.length - 1) _more(sessions.last);
        return _session(context, e, sessions[at], now);
      },
    );
  }

  String _sentence(Exercise e, Measure? main, List<ProgressPoint> shown, ExerciseSession last, DateTime now) {
    final lastDone = '${e.name}, last done ${relativeDay(dayOf(last.startedMs), now, inText: true)}.';
    if (main == null) return lastDone;
    final points = series(shown, main);
    final help = lowerIsBetter(main, e.kind);
    final change = changeText(points, (n) => measureText(main, e, n), now, help: help);
    if (change == null) return lastDone;
    if (help) return '${e.name}: $change.';
    if (change.startsWith('the same')) return '${e.name} is at ${measureText(main, e, points.last.value)}, $change.';
    return '${e.name} is $change.';
  }

  Widget _best(BuildContext context, Exercise e, ExerciseRecord record, DateTime now) {
    final units = settings.value;
    final set = setText(e.kind, record.set_, pounds: units.pounds, miles: units.miles, carry: isLoadedCarry(e));
    final (label, value) = switch (record.kind) {
      RecordKind.heaviestWeight => (e.kind == Kind.bodyweightAdded ? 'Most added weight' : 'Heaviest set', set),
      RecordKind.oneRepMax => ('Estimated one rep max', weightText(record.value)),
      RecordKind.setVolume => ('Most lifted in one set', set),
      RecordKind.mostReps => ('Most reps', set),
      RecordKind.leastAssistance => ('Least help', set),
      RecordKind.longestDuration => ('Longest', set),
      RecordKind.longestDistance => ('Furthest', set),
    };
    return _Pair(
      label,
      under: shortDay(record.startedMs, now),
      value: Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
      onTap: () => openPastWorkout(context, record.workoutId, now: widget.now, source: widget.source),
    );
  }

  Widget _session(BuildContext context, Exercise e, ExerciseSession session, DateTime now) => _Pair(
    capitalised(relativeDay(dayOf(session.startedMs), now, inText: true)),
    value: Text(
      sessionText(
        session.sets,
        e.kind,
        pounds: settings.value.pounds,
        miles: settings.value.miles,
        carry: isLoadedCarry(e),
      ),
      style: TextStyle(color: context.colors.dim),
    ),
    onTap: () => openPastWorkout(context, session.workoutId, now: widget.now, source: widget.source),
  );
}

/// A name on the left and its value on the right, which goes below when there is no room.
class _Pair extends StatelessWidget {
  const _Pair(this.label, {required this.value, required this.onTap, this.under});
  final String label;
  final String? under;
  final Widget value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Ruled(
      line: false,
      minHeight: 48,
      onTap: onTap,
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 16,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label),
                if (under != null)
                  Text(under!, style: Theme.of(context).textTheme.bodySmall!.copyWith(color: context.colors.dim)),
              ],
            ),
            value,
          ],
        ),
      ),
    ),
  );
}
