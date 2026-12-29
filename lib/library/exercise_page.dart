import 'dart:async';
import 'dart:math';

import 'package:fit_app/app.dart';
import 'package:fit_app/library/form_choices.dart';
import 'package:fit_app/library/model_view.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/progress/graph.dart';
import 'package:fit_app/progress/history_page.dart';
import 'package:fit_app/progress/series.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// Opens one exercise: 3D, common mistakes and muscles, with its history a tap away.
Future<void> openExercise(BuildContext context, String id) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ExercisePage(id)));

typedef _Data = ({Exercise exercise, List<ProgressPoint> progress, List<ExerciseRecord> records});

class ExercisePage extends StatefulWidget {
  const ExercisePage(this.id, {super.key, this.now = DateTime.now});
  final String id;
  final DateTime Function() now;

  @override
  State<ExercisePage> createState() => _ExercisePageState();
}

class _ExercisePageState extends State<ExercisePage> {
  String? _mistake;
  var _scrolledAway = false;
  var _deleted = false;

  Future<_Data> _load() async {
    final exercise = await store.exercise(id: widget.id);
    final progress = await store.exerciseProgress(id: widget.id, fromMs: 0);
    final records = await store.exerciseRecords(id: widget.id);
    return (exercise: exercise, progress: progress, records: records);
  }

  Future<void> _delete(Exercise e) async {
    final yes = await confirm(
      context,
      title: 'Delete ${e.name}?',
      body: 'Past workouts and routines that use it keep it.',
      action: 'Delete',
    );
    if (!yes || !mounted) return;
    if (!await attempt(context, () => store.deleteExercise(id: e.id))) return;
    _deleted = true;
    if (mounted) Navigator.pop(context);
    dataChanged.value++;
  }

  @override
  Widget build(BuildContext context) {
    // The words line up with the page, so the arrow itself sits 8 px in.
    final back = Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: IconButton(
          tooltip: 'Back',
          color: context.colors.ink,
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back_ios_new, size: 20),
        ),
      ),
    );
    return Scaffold(
      body: SafeArea(
        child: Loader(
          header: back,
          // A deleted exercise is gone; do not look for it while leaving.
          load: () => _deleted ? Completer<_Data>().future : _load(),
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
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final e = data.exercise;
    final clip = hasClip(e.clipId) ? e.clipId : null;
    final stage = (MediaQuery.sizeOf(context).height * 0.385).clamp(240.0, 420.0);
    final dim = text.bodySmall!.copyWith(color: c.dim);
    return NotificationListener<ScrollUpdateNotification>(
      onNotification: (scroll) {
        final away = scroll.metrics.axis == Axis.vertical && scroll.metrics.pixels > stage * 0.8;
        if (away != _scrolledAway) setState(() => _scrolledAway = away);
        return false;
      },
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (clip != null)
              SizedBox(
                height: stage,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Semantics(
                      container: true,
                      label: '${e.name} in 3D. Drag to turn.',
                      child: ModelView(clip, mistake: _mistake, paused: _scrolledAway),
                    ),
                    Positioned(
                      left: 24,
                      top: 16,
                      child: IgnorePointer(
                        child: ExcludeSemantics(child: Text('Drag to turn', style: dim)),
                      ),
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(header: true, child: Text(e.name, style: text.headlineLarge!.copyWith(fontSize: 32))),
                  const SizedBox(height: 8),
                  Text(
                    muscleText(e.muscles),
                    style: TextStyle(color: c.hotText, fontWeight: FontWeight.w700),
                  ),
                  if (clip == null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text('No 3D movement for this exercise.', style: TextStyle(color: c.dim)),
                    ),
                ],
              ),
            ),
            if (clip != null) FormChoices(e, chosen: _mistake, onChoose: (m) => setState(() => _mistake = m)),
            ..._progress(context, data),
            if (e.custom) Ruled(line: false, child: TextAction('Delete exercise', () => _delete(e), danger: true)),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  /// Your best and how far it has come, with every workout a tap away.
  List<Widget> _progress(BuildContext context, _Data data) {
    final e = data.exercise;
    final dim = Theme.of(context).textTheme.bodySmall!.copyWith(color: context.colors.dim);
    if (data.progress.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
          child: Text('You have not done this exercise yet.', style: TextStyle(color: context.colors.dim)),
        ),
      ];
    }
    final now = widget.now();
    final measure = measuresFor(e, data.progress).firstOrNull;
    final points = measure == null ? const <Point>[] : series(data.progress, measure);
    final numbers = <Widget>[];
    if (measure != null) {
      final lower = lowerIsBetter(measure, e.kind);
      final best = points.map((p) => p.value).reduce(lower ? min : max);
      final record = data.records
          .where((r) => r.kind == (lower ? RecordKind.leastAssistance : RecordKind.heaviestWeight))
          .firstOrNull;
      final reps = measure == Measure.weight && record?.value == best ? record?.set_.reps : null;
      final label = switch (measure) {
        Measure.weight when lower => 'Least help',
        Measure.weight when e.kind == Kind.bodyweightAdded => 'Most added',
        Measure.weight => 'Heaviest',
        _ => measureName(measure, e.kind),
      };
      numbers.add(_number(measureText(measure, e, best), reps == null ? label : '$label, ${plural(reps, 'rep')}', dim));
      if (points.length > 1) {
        final first = points.first, difference = points.last.value - first.value;
        final day = dayOf(first.ms);
        final since = day.year == now.year && day.month == now.month ? shortDay(first.ms, now) : monthName(day, now);
        final by = measureText(measure, e, difference.abs());
        numbers.add(
          _number(
            difference == 0 ? 'Same' : '${difference > 0 ? '+' : '−'}$by',
            lower ? 'Help since $since' : 'Since $since',
            dim,
          ),
        );
      }
    }
    return [
      if (numbers.isNotEmpty) ...[
        const SectionTitle('Your best'),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: isBigText(context)
              ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 16, children: numbers)
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 16,
                  children: [
                    for (final number in numbers) Expanded(child: number),
                    if (numbers.length == 1) const Spacer(),
                  ],
                ),
        ),
      ],
      if (points.length > 1)
        LineGraph(
          points,
          name: measureName(measure!, e.kind),
          format: (n) => measureText(measure, e, n),
          now: now,
          lowerIsBetter: lowerIsBetter(measure, e.kind),
          bare: true,
          height: 90,
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
        child: TextAction('Full history', () => openExerciseHistory(context, e.id, now: widget.now)),
      ),
    ];
  }

  Widget _number(String value, String label, TextStyle dim) => MergeSemantics(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(value, style: Theme.of(context).textTheme.headlineLarge!.copyWith(fontSize: 36)),
        ),
        Text(label, style: dim),
      ],
    ),
  );
}
