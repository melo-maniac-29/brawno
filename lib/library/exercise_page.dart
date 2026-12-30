import 'dart:async';
import 'dart:math';

import 'package:fit_app/app.dart';
import 'package:fit_app/library/form_choices.dart';
import 'package:fit_app/library/how.dart';
import 'package:fit_app/library/model_view.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/progress/history_page.dart';
import 'package:fit_app/progress/series.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/type.dart';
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
  var _turnable = false;
  var _turned = false;
  var _deleted = false;
  final _stage = GlobalKey();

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
      body: 'Your workouts that use it keep it.',
      action: 'Delete',
    );
    if (!yes || !mounted) return;
    if (!await attempt(context, () => store.deleteExercise(id: e.id))) return;
    _deleted = true;
    if (mounted) Navigator.pop(context);
    dataChanged.value++;
  }

  /// Shows the mistake, and the figure with it if that has left the page above.
  void _show(String? mistake) {
    setState(() => _mistake = mistake);
    final stage = _stage.currentContext;
    if (stage == null) return;
    unawaited(
      Scrollable.ensureVisible(
        stage,
        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SubPage(
    top: const PageHead(),
    child: Loader(
      // A deleted exercise is gone; do not look for it while leaving.
      load: () => _deleted ? Completer<_Data>().future : _load(),
      builder: _body,
    ),
  );

  /// 290 high, 220 on a low screen and half of one on its side. Large words under the picture
  /// need room of their own.
  double _stageHeight(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final height = screen.width > screen.height ? screen.height / 2 : (screen.height < 600 ? 220.0 : 290.0);
    return isBigText(context) ? max(height, min(MediaQuery.textScalerOf(context).scale(200), 400)) : height;
  }

  Widget _body(BuildContext context, _Data data) {
    final dim = context.colors.dim;
    final e = data.exercise;
    final clip = hasClip(e.clipId) ? e.clipId : null;
    final stage = _stageHeight(context);
    final works = worksText(e);
    return NotificationListener<ScrollUpdateNotification>(
      onNotification: (scroll) {
        final away = scroll.metrics.axis == Axis.vertical && scroll.metrics.pixels > stage * 0.8;
        if (away != _scrolledAway) setState(() => _scrolledAway = away);
        return false;
      },
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (clip != null)
              SizedBox(
                key: _stage,
                height: stage,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerMove: (_) {
                        if (_turnable && !_turned) setState(() => _turned = true);
                      },
                      child: Semantics(
                        container: true,
                        label: '${e.name} in 3D${_turnable ? ', drag to turn' : ''}',
                        child: ModelView(
                          clip,
                          mistake: _mistake,
                          paused: _scrolledAway,
                          onTurnable: (can) => setState(() => _turnable = can),
                        ),
                      ),
                    ),
                    if (_turnable && !_turned)
                      Positioned(
                        left: 24,
                        top: 16,
                        child: IgnorePointer(
                          child: ExcludeSemantics(
                            child: Text('Drag to turn', style: AppType.small.copyWith(color: dim)),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Lean(e.name, AppType.question.copyWith(fontSize: 40), header: true),
                  if (howText(e) case final how?) ...[
                    const SizedBox(height: 12),
                    Text(how, style: AppType.text.copyWith(fontSize: 18)),
                  ],
                  if (works.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(works, style: AppType.text.copyWith(color: dim)),
                  ],
                ],
              ),
            ),
            if (clip != null) FormChoices(e, chosen: _mistake, onChoose: _show),
            ..._best(context, data),
            if (e.custom)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                  child: QuietAction('Delete this exercise', () => _delete(e)),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Your best, when, and how far it has come, with every time one tap away. Nothing for an
  /// exercise never done.
  List<Widget> _best(BuildContext context, _Data data) {
    final e = data.exercise;
    if (data.progress.isEmpty) return const [];
    final all = Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
        child: QuietAction('All your times', () => openExerciseHistory(context, e.id, now: widget.now)),
      ),
    );
    final measure = measuresFor(e, data.progress).firstOrNull;
    if (measure == null) return [all];
    final now = widget.now();
    final points = series(data.progress, measure);
    final help = lowerIsBetter(measure, e.kind);
    final best = points.map((p) => p.value).reduce(help ? min : max);
    final record = data.records
        .where((r) => r.kind == (help ? RecordKind.leastAssistance : RecordKind.heaviestWeight))
        .firstOrNull;
    final reps = measure == Measure.weight && record?.value == best ? record?.set_.reps : null;
    final day = relativeDay(dayOf(points.firstWhere((p) => p.value == best).ms), now, inText: true);
    final when = [
      if (measure == Measure.weight && help) 'of help',
      if (measure == Measure.weight && e.kind == Kind.bodyweightAdded) 'added',
      if (reps != null) plural(reps, 'time'),
      day == 'today' || day == 'yesterday' ? day : 'on $day',
    ].join(', ');

    String format(int value) => measureText(measure, e, value);
    final first = points.first;
    String? change;
    // Alike as written is alike.
    if (format(first.value) != format(best)) {
      final since = sinceText(first.ms, now);
      final recent = since.startsWith(RegExp(r'\d'));
      change =
          '${format((best - first.value).abs())} ${help ? 'less help' : 'more'} than ${recent ? 'on' : 'in'} $since';
    }

    // "30 kg": the number large, its unit small beside it.
    final written = format(best);
    final space = written.indexOf(' ');
    final number = space < 0 ? written : written.substring(0, space);
    final unit = space < 0 ? '' : written.substring(space);
    final said = switch (unit) {
      ' kg' => '$number kilograms',
      ' lb' => '$number pounds',
      _ => written,
    };
    final dim = context.colors.dim;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
        child: MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Your best', style: AppType.weight(700, 17)),
              const SizedBox(height: 4),
              Semantics(
                label: said,
                excludeSemantics: true,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text.rich(
                    TextSpan(
                      text: number,
                      children: [
                        TextSpan(
                          text: unit,
                          style: AppType.weight(650, 16).copyWith(color: dim),
                        ),
                      ],
                    ),
                    style: AppType.number(4),
                    textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
                  ),
                ),
              ),
              Text(when, style: AppType.text),
              if (change != null) Text(change, style: AppType.text.copyWith(color: dim)),
            ],
          ),
        ),
      ),
      all,
    ];
  }
}
