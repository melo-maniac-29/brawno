import 'package:fit_app/workout/open_workout.dart';
import 'package:fit_app/library/model_view.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/routine_editor.dart';
import 'package:fit_app/workout/routine_page.dart';
import 'package:material_ui/material_ui.dart';

typedef _Data = ({
  List<Routine> routines,
  Routine? next,
  Workout? active,
  List<WorkoutSummary> past,
  Map<String, Exercise> exercises,
});

Future<_Data> _load() async {
  final routines = await store.routines();
  final nextId = await store.nextRoutine();
  return (
    routines: routines,
    next: routines.where((r) => r.id == nextId).firstOrNull,
    active: await store.activeWorkout(),
    past: await store.workouts(limit: 100),
    exercises: await exercisesById([
      for (final r in routines)
        for (final e in r.exercises) e.exerciseId,
    ]),
  );
}

class WorkoutTab extends StatefulWidget {
  const WorkoutTab({super.key});

  @override
  State<WorkoutTab> createState() => _WorkoutTabState();
}

class _WorkoutTabState extends State<WorkoutTab> {
  var _scrolledAway = false;
  var _reload = 0;

  Future<void> _workout({int? routineId}) async {
    await openWorkout(context, routineId: routineId);
    if (mounted) setState(() => _reload++);
  }

  void _newRoutine() => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const RoutineEditor()));

  @override
  Widget build(BuildContext context) => Loader(
    of: _reload,
    header: const PageTitle('Workout'),
    load: _load,
    builder: (context, data) {
      final active = data.active;
      final next = data.next;
      if (active == null && next == null) return _empty(context);
      return NotificationListener<ScrollUpdateNotification>(
        onNotification: (scroll) {
          final away = scroll.metrics.pixels > 300;
          if (away != _scrolledAway) setState(() => _scrolledAway = away);
          return false;
        },
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              active != null ? _running(context, active) : _next(context, next!, data.exercises),
              const SizedBox(height: 12),
              for (final routine in data.routines)
                if (active != null || routine.id != next!.id) _row(context, routine, data),
              Ruled(
                child: SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 16,
                    children: [
                      if (active == null) TextAction('Empty workout', _workout),
                      TextAction('New routine', _newRoutine),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );

  Widget _empty(BuildContext context) => LayoutBuilder(
    builder: (context, size) => SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: size.maxHeight),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const PageTitle('Workout'),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                'No routines yet. Make one, or just start and add exercises as you go.',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: Column(
                children: [
                  MainButton('Empty workout', _workout),
                  const SizedBox(height: 8),
                  TextAction('New routine', _newRoutine),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _next(BuildContext context, Routine next, Map<String, Exercise> exercises) => _hero(
    context,
    heading: '${next.name}\nis next',
    detail: routineSummary(next),
    exercise: exercises[next.exercises.firstOrNull?.exerciseId],
    button: MainButton('Start ${next.name}', () => _workout(routineId: next.id)),
  );

  Widget _running(BuildContext context, Workout active) {
    final sets = [for (final e in active.exercises) ...e.sets];
    final current =
        active.exercises.where((e) => e.sets.any((s) => s.id == active.currentSet)).firstOrNull ??
        active.exercises.firstOrNull;
    return _hero(
      context,
      heading: '${active.name}\nis running',
      detail: '${sets.where((s) => s.doneAtMs != null).length} of ${plural(sets.length, 'set')} done',
      exercise: current?.exercise,
      button: MainButton('Continue ${active.name}', _workout),
    );
  }

  /// The big 3D body with the name over it and the button under it.
  Widget _hero(
    BuildContext context, {
    required String heading,
    required String detail,
    required Exercise? exercise,
    required Widget button,
  }) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return Stack(
      children: [
        if (exercise != null)
          Positioned.fill(
            top: 40,
            bottom: 60,
            left: 60,
            child: ExcludeSemantics(
              child: hasClip(exercise.clipId)
                  ? ModelView(exercise.clipId!, paused: _scrolledAway)
                  : ExerciseImage(pictureId(exercise)),
            ),
          ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: 120,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [c.bg.withValues(alpha: 0), c.bg],
                  stops: const [0, 0.74],
                ),
              ),
            ),
          ),
        ),
        // Text and button set the height, so large text makes the hero taller.
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 424, minWidth: double.infinity),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 26, 20, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(heading, style: text.displaySmall),
                    const SizedBox(height: 10),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 160),
                      child: Text(detail, style: TextStyle(color: c.dim)),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                button,
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _row(BuildContext context, Routine routine, _Data data) {
    final c = context.colors;
    // The history does not say which routine a workout came from; the name does.
    final last = data.past.where((w) => w.name == routine.name).firstOrNull;
    final pictures = [for (final e in routine.exercises.take(3)) pictureId(data.exercises[e.exerciseId]!)];
    return Ruled(
      minHeight: 94,
      onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => RoutinePage(routine.id))),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(routine.name, style: Theme.of(context).textTheme.titleMedium),
                Text(
                  last == null
                      ? plural(routine.exercises.length, 'exercise')
                      : 'Last done ${relativeDay(dayOf(last.startedMs), DateTime.now(), inText: true)}',
                  style: TextStyle(color: c.dim),
                ),
              ],
            ),
          ),
          if (!isBigText(context))
            for (final id in pictures) SizedBox(width: 58, height: 76, child: ExerciseImage(id)),
        ],
      ),
    );
  }
}
