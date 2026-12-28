import 'dart:async';
import 'dart:math';

import 'package:fit_app/app.dart';
import 'package:fit_app/library/model_view.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// Opens one exercise: 3D, common mistakes, muscles and past sets.
Future<void> openExercise(BuildContext context, String id) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ExercisePage(id)));

typedef _Data = ({Exercise exercise, List<Mistake> mistakes, List<ExerciseSession> history});

class ExercisePage extends StatefulWidget {
  const ExercisePage(this.id, {super.key});
  final String id;

  @override
  State<ExercisePage> createState() => _ExercisePageState();
}

class _ExercisePageState extends State<ExercisePage> {
  String? _mistake;
  var _scrolledAway = false;
  var _deleted = false;

  Future<_Data> _load() async {
    final exercise = await store.exercise(id: widget.id);
    final clip = exercise.clipId;
    // A custom exercise has no mistakes of its own; the movement it borrows does.
    final source = exercise.custom && clip != null ? await store.exercise(id: clip) : exercise;
    final history = await store.exerciseHistory(exerciseId: widget.id, limit: 10);
    return (exercise: exercise, mistakes: source.mistakes, history: history);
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
    final back = TopBar(left: TextAction('Back', () => Navigator.pop(context)));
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
    final stage = min(420.0, MediaQuery.sizeOf(context).height * 0.5);
    final now = DateTime.now();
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
                      label: '${e.name} in 3D. Drag to turn.',
                      child: ModelView(clip, mistake: _mistake, interactive: true, paused: _scrolledAway),
                    ),
                    // The figure fades into the page.
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: 56,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [c.bg.withValues(alpha: 0), c.bg],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(e.name, style: text.titleMedium!.copyWith(fontSize: 23, fontWeight: FontWeight.w700)),
                  Text(muscleText(e.muscles), style: TextStyle(color: c.hotText)),
                  if (clip == null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text('No 3D movement for this exercise.', style: TextStyle(color: c.dim)),
                    ),
                ],
              ),
            ),
            if (clip != null && data.mistakes.isNotEmpty) ...[
              _choice(context, 'Good form', null),
              for (final m in data.mistakes) _choice(context, m.label, m.id),
            ],
            if (data.history.isNotEmpty) ...[
              const SectionTitle('Recent'),
              for (final session in data.history)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 16,
                    children: [
                      Text(capitalised(relativeDay(dayOf(session.startedMs), now, inText: true))),
                      Text(
                        sessionText(
                          session.sets,
                          e.kind,
                          pounds: settings.value.pounds,
                          miles: settings.value.miles,
                          carry: isLoadedCarry(e),
                        ),
                        style: TextStyle(color: c.dim),
                      ),
                    ],
                  ),
                ),
            ],
            if (e.custom) Ruled(line: false, child: TextAction('Delete exercise', () => _delete(e), danger: true)),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  Widget _choice(BuildContext context, String label, String? mistake) {
    final c = context.colors;
    final selected = _mistake == mistake;
    final style = TextStyle(color: selected ? c.ink : c.dim, fontWeight: selected ? FontWeight.w700 : null);
    return Ruled(
      line: false,
      minHeight: 48,
      selected: selected,
      onTap: () => setState(() => _mistake = mistake),
      child: Row(
        spacing: 16,
        children: [
          Expanded(child: Text(label, style: style)),
          if (selected && mistake != null)
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('Mistake', style: style.copyWith(color: c.hotText)),
              ),
            ),
        ],
      ),
    );
  }
}
