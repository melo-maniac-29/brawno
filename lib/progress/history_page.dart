import 'package:fit_app/app.dart';
import 'package:fit_app/progress/graph.dart';
import 'package:fit_app/progress/series.dart';
import 'package:fit_app/progress/source.dart';
import 'package:fit_app/progress/stuck.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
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

  Future<void> _show(List<Measure> measures, Measure now, Kind kind) async {
    final chosen = await chooseOption<Measure>(
      context,
      title: 'What to show',
      current: now,
      options: [for (final m in measures) (m, null, measureName(m, kind), measureAbout(m))],
    );
    if (chosen != null && mounted) setState(() => _measure = chosen);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Loader(
        header: const PageHead(),
        load: _load,
        builder: (context, data) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const PageHead(),
            Expanded(child: _body(context, data)),
          ],
        ),
      ),
    ),
  );

  Widget _name(Exercise e) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
    child: Headline(e.name, AppType.question.copyWith(fontSize: 40), header: true),
  );

  Widget _body(BuildContext context, _Data data) {
    final e = data.exercise;
    final dim = AppType.text.copyWith(color: context.colors.dim);
    if (data.latest.isEmpty) {
      final said = widget.source.own ? 'You have not done this yet.' : '${e.name} has not been done yet.';
      return ListView(
        children: [
          _name(e),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(said, style: AppType.say),
          ),
          if (widget.source.own)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
              child: Text('After your first time, what you lift shows here as a line.', style: dim),
            ),
        ],
      );
    }

    final now = widget.now();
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

    // A best of no added weight is no best.
    final records = [
      for (final r in data.records)
        if (r.value != 0 || e.kind != Kind.bodyweightAdded) r,
    ];

    final top = <Widget>[
      _name(e),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
        child: Text(
          _sentence(e, measures.firstOrNull, data.progress, shown, data.latest.first, now),
          style: AppType.say,
        ),
      ),
      if (widget.source.own) NextWeight(e),
      if (measure != null) ...[
        if (points.length < 2 && data.progress.length > 1 && range != 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 16,
              children: [
                Text(
                  points.isEmpty
                      ? 'Nothing in the last ${ranges[range]}.'
                      : 'Once in the last ${ranges[range]}: ${valueText(measure, e, points.single.value)}.',
                  style: dim,
                ),
                QuietAction('All', () => setState(() => _range = 0)),
              ],
            ),
          )
        else if (points.length < 2)
          // The sentence above has said what there is.
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
            child: Text(points.isEmpty ? 'Nothing to draw yet.' : 'Do it again and the line starts.', style: dim),
          )
        else
          LineGraph(
            points,
            name: measureName(measure, e.kind),
            format: (n) => valueText(measure, e, n),
            now: now,
            step: groundStep(measure),
            lowerIsBetter: lowerIsBetter(measure, e.kind),
            detail: (i) => measure == Measure.weight ? _times(shown, points[i].ms) : null,
            onOpen: (i) => openPastWorkout(
              context,
              shown.firstWhere((p) => p.startedMs == points[i].ms).workoutId,
              now: widget.now,
              source: widget.source,
            ),
          ),
        if (measure == Measure.oneRepMax)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
            child: Text(guessAbout, style: AppType.small.copyWith(color: context.colors.dim)),
          ),
        RangeWords(range, (r) => setState(() => _range = r)),
        if (measures.length > 1)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Align(
              alignment: Alignment.centerLeft,
              child: QuietAction(
                'Shows: ${measureName(measure, e.kind).toLowerCase()}',
                () => _show(measures, measure, e.kind),
              ),
            ),
          ),
      ],
      if (widget.source.own) StuckNote(e, now: widget.now),
      if (records.isNotEmpty) ...[
        const SectionTitle('Your best'),
        for (final record in records) _best(context, e, record, now),
      ],
      const SectionTitle('Every time'),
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

  /// The times of the heaviest weight of the workout at [ms], as "10 times".
  static String? _times(List<ProgressPoint> shown, int ms) {
    final reps = shown.firstWhere((p) => p.startedMs == ms).weightReps;
    return reps == null ? null : plural(reps, 'time');
  }

  /// Never a telling-off: what is less than before is not compared, the best is said.
  String _sentence(
    Exercise e,
    Measure? main,
    List<ProgressPoint> all,
    List<ProgressPoint> shown,
    ExerciseSession last,
    DateTime now,
  ) {
    if (main != null) {
      final help = lowerIsBetter(main, e.kind);
      String said(int n) => measureText(main, e, n);
      final ever = series(all, main);
      if (ever.length == 1) {
        final reps = main == Measure.weight ? all.single.weightReps : null;
        return 'Once so far: ${valueText(main, e, ever.single.value)}'
            '${reps == null ? '' : ', ${plural(reps, 'time')}'}.';
      }
      final compared = thenAndNow(e, main, shown, now);
      if (compared != null) return compared.said;
      if (ever.isNotEmpty) {
        // Of the same weight, the day of the most times, as the rows of bests under it say.
        int value(ProgressPoint p) => series([p], main).single.value;
        int reps(ProgressPoint p) => main == Measure.weight ? p.weightReps ?? 0 : 0;
        final top = all.where((p) => series([p], main).isNotEmpty).reduce((a, b) {
          final by = (value(b) - value(a)) * (help ? -1 : 1);
          return by > 0 || (by == 0 && reps(b) > reps(a)) ? b : a;
        });
        final best = (ms: top.startedMs, value: value(top));
        if (said(ever.last.value) != said(best.value)) {
          final whose = widget.source.own ? 'Your best' : 'The best';
          return '$whose was ${said(best.value)}${help ? ' help' : ''}, on ${shortDay(best.ms, now)}.';
        }
      }
    }
    final day = relativeDay(dayOf(last.startedMs), now, inText: true);
    final on = day == 'today' || day == 'yesterday' ? day : 'on $day';
    return 'Last time $on.';
  }

  Widget _best(BuildContext context, Exercise e, ExerciseRecord record, DateTime now) {
    final units = settings.value;
    final v = record.set_;
    final carry = isLoadedCarry(e);
    String whole() => setText(e.kind, v, pounds: units.pounds, miles: units.miles, carry: carry);
    // "75 kg, 8 times".
    String times() {
      final reps = v.reps;
      final grams = v.weightGrams;
      if (reps == null || grams == null || e.kind == Kind.bodyweightReps || noWeightAdded(e.kind, grams)) {
        return whole();
      }
      final sign = e.kind == Kind.bodyweightAdded ? '+' : '';
      final help = e.kind == Kind.bodyweightAssisted ? ' help' : '';
      return '$sign${weightText(grams)}$help, ${reps == 1 ? 'once' : '$reps times'}';
    }

    final day = shortDay(record.startedMs, now);
    final (label, under, value) = switch (record.kind) {
      RecordKind.heaviestWeight => (
        e.kind == Kind.bodyweightAdded ? 'Most added weight' : 'Heaviest set',
        day,
        times(),
      ),
      RecordKind.oneRepMax => ('Your best single lift, about', 'Worked out from ${times()}', aboutWeight(record.value)),
      RecordKind.setVolume => ('Most in one set', times(), weightText(record.value)),
      RecordKind.mostReps => ('Most times', day, times()),
      RecordKind.leastAssistance => ('Least help', day, times()),
      RecordKind.longestDuration => ('Longest', day, whole()),
      RecordKind.longestDistance => ('Furthest', day, whole()),
    };
    return _Pair(
      label,
      under: under,
      value: Text(value, style: AppType.weight(650, 16)),
      onTap: () => openPastWorkout(context, record.workoutId, now: widget.now, source: widget.source),
    );
  }

  Widget _session(BuildContext context, Exercise e, ExerciseSession session, DateTime now) {
    final (:work, :warmUp) = setsText(
      [for (final (i, v) in session.sets.indexed) (v, session.setTypes[i])],
      e.kind,
      pounds: settings.value.pounds,
      miles: settings.value.miles,
      carry: isLoadedCarry(e),
    );
    return _Pair(
      capitalised(relativeDay(dayOf(session.startedMs), now, inText: true)),
      value: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (work.isNotEmpty) Text(work, textAlign: TextAlign.end, style: AppType.text),
          if (warmUp.isNotEmpty)
            Text(
              warmUp,
              textAlign: TextAlign.end,
              style: AppType.small.copyWith(color: context.colors.dim),
            ),
        ],
      ),
      onTap: () => openPastWorkout(context, session.workoutId, now: widget.now, source: widget.source),
    );
  }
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
    child: Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 78),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            child: SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                runAlignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 16,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(label, style: AppType.weight(600, 19)),
                      if (under != null) Text(under!, style: AppType.small.copyWith(color: context.colors.dim)),
                    ],
                  ),
                  value,
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
