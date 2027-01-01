import 'dart:async';
import 'dart:math';

import 'package:fit_app/app.dart';
import 'package:fit_app/library/form_choices.dart';
import 'package:fit_app/library/how.dart';
import 'package:fit_app/library/model_view.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/plans/plan_page.dart' show sentences;
import 'package:fit_app/progress/graph.dart';
import 'package:fit_app/progress/history_page.dart';
import 'package:fit_app/progress/series.dart';
import 'package:fit_app/progress/stuck.dart';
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

typedef _Data = ({
  Exercise exercise,
  List<ProgressPoint> progress,
  List<ExerciseRecord> records,
  List<ExerciseSession> last,
});

class ExercisePage extends StatefulWidget {
  const ExercisePage(this.id, {super.key, this.now = DateTime.now});
  final String id;
  final DateTime Function() now;

  @override
  State<ExercisePage> createState() => _ExercisePageState();
}

class _ExercisePageState extends State<ExercisePage> {
  var _deleted = false;

  Future<_Data> _load() async {
    final exercise = await store.exercise(id: widget.id);
    final progress = await store.exerciseProgress(id: widget.id, fromMs: 0);
    final records = await store.exerciseRecords(id: widget.id);
    final last = await store.exerciseHistory(exerciseId: widget.id, limit: 3);
    return (exercise: exercise, progress: progress, records: records, last: last);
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

  Future<void> _watch(Exercise e, String? mistake) async {
    if (!ModalRoute.of(context)!.isCurrent) return;
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => MovementPage(e, mistake: mistake)));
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

  /// How to do it, one short step under the other.
  List<Widget> _steps(BuildContext context, List<String> steps) => [
    for (final (i, step) in steps.indexed)
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: MergeSemantics(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 16,
            children: [
              if (steps.length > 1) Text('${i + 1}', style: AppType.text.copyWith(color: context.colors.dim)),
              Expanded(child: Text(step, style: AppType.text)),
            ],
          ),
        ),
      ),
  ];

  Widget _body(BuildContext context, _Data data) {
    final dim = context.colors.dim;
    final e = data.exercise;
    final clip = hasClip(e.clipId) ? e.clipId : null;
    final works = worksText(e);
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Headline(e.name, AppType.question, header: true),
                if (works.isNotEmpty) Text(works, style: AppType.text.copyWith(color: dim)),
              ],
            ),
          ),
          if (clip != null) ...[
            const SizedBox(height: 24),
            ValueRow(
              'Watch the movement',
              under: 'Needs internet the first time',
              forward: true,
              onTap: () => _watch(e, null),
            ),
            Divider(height: 1, thickness: 1, indent: 24, endIndent: 24, color: context.colors.line),
          ],
          if (howText(e) case final how?) ...[
            const SectionTitle('How to do it'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(children: _steps(context, sentences(how))),
            ),
          ],
          if (clip != null) FormChoices.list(e, onChoose: (mistake) => _watch(e, mistake)),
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
      if (reps != null) plural(reps, 'time'),
      day == 'today' || day == 'yesterday' ? day : 'on $day',
    ].join(', ');

    final once = points.length == 1;
    final compared = once ? 'Do it again and the line starts.' : thenAndNow(e, measure, data.progress, now)?.said;

    // "30 kg": the number large, its unit small beside it.
    final written = valueText(measure, e, best);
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
      const SizedBox(height: 16),
      for (final (i, session) in data.last.indexed) ...[
        if (i == 0) const SectionTitle('Last times'),
        _time(context, e, session, now),
      ],
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
        child: MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(header: true, child: Text('Your best', style: AppType.weight(600, 23))),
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
              if (compared != null) Text(compared, style: AppType.text.copyWith(color: dim)),
            ],
          ),
        ),
      ),
      NextWeight(e),
      if (points.length > 1)
        LineGraph(
          points,
          name: measureName(measure, e.kind),
          format: (n) => valueText(measure, e, n),
          now: now,
          step: groundStep(measure),
          lowerIsBetter: help,
          onOpen: (i) => openExerciseHistory(context, e.id, now: widget.now),
        ),
      StuckNote(e, now: widget.now),
      all,
    ];
  }

  /// The day of one time, and what was done on it.
  Widget _time(BuildContext context, Exercise e, ExerciseSession session, DateTime now) {
    final sets = setsText(
      [for (final (i, v) in session.sets.indexed) (v, session.setTypes[i])],
      e.kind,
      pounds: settings.value.pounds,
      miles: settings.value.miles,
      carry: isLoadedCarry(e),
    );
    final day = capitalised(relativeDay(dayOf(session.startedMs), now, inText: true));
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 16,
          children: [
            Text(day, style: AppType.text.copyWith(color: context.colors.dim)),
            Text(sets.work.isEmpty ? sets.warmUp : sets.work, style: AppType.weight(600, 16)),
          ],
        ),
      ),
    );
  }
}

/// The 3D figure of one exercise: the only place for it. The right way, and each common mistake.
class MovementPage extends StatefulWidget {
  const MovementPage(this.exercise, {super.key, this.mistake});
  final Exercise exercise;

  /// Id of the mistake to begin with; null for the right way.
  final String? mistake;

  @override
  State<MovementPage> createState() => _MovementPageState();
}

class _MovementPageState extends State<MovementPage> {
  late String? _mistake = widget.mistake;
  var _turnable = false;
  var _turned = false;
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Shows the mistake, and the figure with it if that has left the page above.
  void _show(String? mistake) {
    setState(() => _mistake = mistake);
    if (MediaQuery.disableAnimationsOf(context)) return _scroll.jumpTo(0);
    unawaited(_scroll.animateTo(0, duration: const Duration(milliseconds: 200), curve: Curves.easeOut));
  }

  /// 360 high, 220 on a low screen and half of one on its side. Large words under the picture
  /// need room of their own.
  double _stageHeight(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final height = screen.width > screen.height ? screen.height / 2 : (screen.height < 700 ? 220.0 : 360.0);
    return isBigText(context) ? max(height, min(MediaQuery.textScalerOf(context).scale(200), 400)) : height;
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.exercise;
    return SubPage(
      top: const PageHead(),
      // Not a lazy list: the native view must stay while the choices under it are read.
      child: SingleChildScrollView(
        controller: _scroll,
        padding: const EdgeInsets.only(bottom: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: _stageHeight(context),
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
                        e.clipId!,
                        mistake: _mistake,
                        onTurnable: (can) => setState(() => _turnable = can),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // Under the figure, where nothing of a tall machine stands. Its room is kept, so nothing jumps.
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
              child: SizedBox(
                height: MediaQuery.textScalerOf(context).scale(20),
                child: _turnable && !_turned
                    ? ExcludeSemantics(
                        child: Text('Drag to turn', style: AppType.small.copyWith(color: context.colors.dim)),
                      )
                    : null,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
              child: Semantics(header: true, child: Text(e.name, style: AppType.part)),
            ),
            FormChoices(e, chosen: _mistake, onChoose: _show),
          ],
        ),
      ),
    );
  }
}
