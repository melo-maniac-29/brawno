import 'dart:async';

import 'package:fit_app/workout/open_workout.dart';
import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/plans/share_page.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/team/team_page.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/routine_editor.dart';
import 'package:fit_app/workout/sections.dart';
import 'package:material_ui/material_ui.dart';

typedef _Data = ({Routine routine, Workout? active, Map<String, Exercise> exercises, Map<String, Values> last});

class RoutinePage extends StatefulWidget {
  const RoutinePage(this.id, {super.key});
  final int id;

  @override
  State<RoutinePage> createState() => _RoutinePageState();
}

class _RoutinePageState extends State<RoutinePage> {
  var _reload = 0;
  var _busy = false;
  var _deleted = false;

  Future<_Data> _load() async {
    final routine = (await store.routines()).where((r) => r.id == widget.id).firstOrNull;
    if (routine == null) throw StateError('That routine does not exist');
    final exercises = await exercisesById([for (final e in routine.exercises) e.exerciseId]);
    final last = <String, Values>{};
    for (final id in exercises.keys) {
      final session = (await store.exerciseHistory(exerciseId: id, limit: 1)).firstOrNull;
      if (session?.sets.firstOrNull case final set?) last[id] = set;
    }
    return (routine: routine, active: await store.activeWorkout(), exercises: exercises, last: last);
  }

  Future<void> _duplicate() async {
    if (_busy) return;
    _busy = true;
    var copy = 0;
    final made = await attempt(context, () async => copy = await store.duplicateRoutine(id: widget.id));
    _busy = false;
    if (!made || !mounted) return;
    Navigator.pushReplacement(context, MaterialPageRoute<void>(builder: (_) => RoutinePage(copy)));
    dataChanged.value++;
  }

  Future<void> _delete(Routine routine) async {
    final yes = await confirm(
      context,
      title: 'Delete ${routine.name}?',
      body: 'Your past workouts stay.',
      action: 'Delete',
    );
    if (!yes || !mounted) return;
    if (!await attempt(context, () => store.deleteRoutine(id: routine.id))) return;
    _deleted = true;
    if (mounted) Navigator.pop(context);
    dataChanged.value++;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Loader(
          of: _reload,
          header: const PageTop(back: true),
          load: () => _deleted ? Completer<_Data>().future : _load(),
          builder: (context, data) => Column(
            children: [
              PageTop(
                back: true,
                action: SlantButton(
                  'Edit',
                  () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => RoutineEditor(id: widget.id))),
                ),
              ),
              Expanded(child: _body(context, data)),
              _start(data),
              if (data.routine.exercises.isNotEmpty)
                TeamEntry(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
                  routine: (name: data.routine.name, save: () async => widget.id),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _start(_Data data) {
    final active = data.active;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
      child: MainButton(active == null ? 'Start ${data.routine.name}' : 'Continue ${active.name}', () async {
        await openWorkout(context, routineId: active == null ? widget.id : null);
        if (mounted) setState(() => _reload++);
      }),
    );
  }

  Widget _body(BuildContext context, _Data data) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final routine = data.routine;
    return ListView(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(routine.name, style: text.headlineLarge),
              Text(routineSummary(routine, data.exercises), style: TextStyle(color: c.dim)),
            ],
          ),
        ),
        if (routine.exercises.isNotEmpty)
          ExerciseLine([for (final e in mainPart(routine).take(5)) pictureId(data.exercises[e.exerciseId]!)]),
        ...inSections(routine.exercises, (e) => e.section, (entry) => _exercise(context, entry, data)),
        Ruled(
          child: SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 16,
              children: [
                SlantButton(
                  'Share',
                  () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(builder: (_) => SharePage(routineId: routine.id)),
                  ),
                ),
                SlantButton('Duplicate', _duplicate),
                SlantButton('Delete', () => _delete(routine)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _exercise(BuildContext context, RoutineExercise entry, _Data data) {
    final c = context.colors;
    final e = data.exercises[entry.exerciseId]!;
    final last = data.last[entry.exerciseId];
    return Ruled(
      minHeight: 80,
      onTap: () => openExercise(context, e.id),
      child: Row(
        children: [
          SizedBox(width: 64, height: 56, child: ExerciseImage(pictureId(e))),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(e.name, style: Theme.of(context).textTheme.titleSmall),
                Text(
                  [
                    entry.section == Section.workout ? plural(entry.sets.length, 'set') : aroundText(e, entry.sets),
                    if (last != null && entry.section == Section.workout)
                      'last time ${setText(e.kind, last, pounds: settings.value.pounds, miles: settings.value.miles, carry: isLoadedCarry(e))}',
                  ].join(', '),
                  style: Theme.of(context).textTheme.bodySmall!.copyWith(color: c.dim),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
