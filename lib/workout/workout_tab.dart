import 'dart:math';

import 'package:fit_app/workout/open_workout.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/first/ready_plans.dart';
import 'package:fit_app/first/setup_page.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/shapes.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/routine_editor.dart';
import 'package:fit_app/workout/routine_page.dart';
import 'package:material_ui/material_ui.dart';

typedef _Data = ({
  List<Routine> routines,
  Routine? next,
  Workout? active,

  /// The routine the running workout came from.
  int? activeRoutine,

  /// When each routine was last started.
  Map<int, int> lastDone,
  Map<String, Exercise> exercises,
});

Future<_Data> _load() async {
  final routines = await store.routines();
  final nextId = await store.nextRoutine();
  return (
    routines: routines,
    next: routines.where((r) => r.id == nextId).firstOrNull,
    active: await store.activeWorkout(),
    activeRoutine: await store.activeRoutine(),
    lastDone: {for (final (id, startedMs) in await store.lastDone()) id: startedMs},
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
  var _reload = 0;

  Future<void> _workout({int? routineId}) async {
    await openWorkout(context, routineId: routineId);
    if (mounted) setState(() => _reload++);
  }

  /// Puts [moved] where [place] is. Shown at once, then read again.
  Future<void> _move(List<Routine> routines, Routine moved, Routine place) async {
    final to = routines.indexOf(place);
    setState(() {
      routines
        ..remove(moved)
        ..insert(to, moved);
    });
    await attempt(context, () => store.moveRoutine(id: moved.id, toIndex: to));
    if (mounted) setState(() => _reload++);
  }

  Future<void> _newRoutine() async {
    final ready = await choose(context, 'New routine', [('Ready plan', true), ('Own routine', false)]);
    if (ready == null || !mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => ready ? SetupPage(SetupChoices()) : const RoutineEditor()),
    );
  }

  @override
  Widget build(BuildContext context) => Loader(
    of: _reload,
    header: const Brand(),
    load: _load,
    builder: (context, data) {
      final active = data.active;
      final next = data.next;
      if (active == null && next == null) return _empty(context);
      // All but the one in the hero.
      final shown = active != null ? data.activeRoutine : next!.id;
      final others = [
        for (final routine in data.routines)
          if (routine.id != shown) routine,
      ];
      return LayoutBuilder(
        builder: (context, size) {
          // Leaves the first of the other routines peeking in from below.
          final height = (size.maxHeight - 192).clamp(360.0, 520.0);
          // Long-press to drag; a screen reader gets "Move up" and "Move down".
          return ReorderableListView.builder(
            header: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Brand(),
                active != null ? _running(context, active, height) : _next(context, next!, data.exercises, height),
              ],
            ),
            itemCount: others.length,
            itemBuilder: (context, i) =>
                KeyedSubtree(key: ValueKey(others[i].id), child: _row(context, others[i], data)),
            onReorderItem: (from, to) => _move(data.routines, others[from], others[to]),
            proxyDecorator: (child, _, _) => Material(color: context.colors.up, child: child),
            footer: Ruled(
              child: SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 16,
                  children: [
                    if (active == null) TextAction('Empty workout', _workout),
                    TextAction('New routine', _newRoutine, end: active == null),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );

  Widget _empty(BuildContext context) => FillScroll(
    children: [
      const Brand(),
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: ExerciseLine(['dumbbell-bench-press', 'barbell-squat', 'dumbbell-curl'], height: 240),
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Say('No routines yet. Make one, or just start and add exercises as you go.'),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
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
    ],
  );

  Widget _next(BuildContext context, Routine next, Map<String, Exercise> exercises, double height) => _hero(
    context,
    height: height,
    over: 'Next',
    name: next.name,
    detail: next.exercises.isEmpty
        ? 'No exercises'
        : '${plural(next.exercises.length, 'exercise')},\nabout ${routineMinutes(next)} min',
    exercise: exercises[next.exercises.firstOrNull?.exerciseId],
    button: MainButton('Start ${next.name}', () => _workout(routineId: next.id)),
  );

  Widget _running(BuildContext context, Workout active, double height) {
    final sets = [for (final e in active.exercises) ...e.sets];
    final current =
        active.exercises.where((e) => e.sets.any((s) => s.id == active.currentSet)).firstOrNull ??
        active.exercises.firstOrNull;
    return _hero(
      context,
      height: height,
      over: 'Running',
      name: active.name,
      detail: '${sets.where((s) => s.doneAtMs != null).length} of ${plural(sets.length, 'set')} done',
      exercise: current?.exercise,
      button: MainButton('Continue ${active.name}', _workout),
    );
  }

  /// The giant name, the big 3D body behind it and the button, over the dim curves of the logo.
  Widget _hero(
    BuildContext context, {
    required double height,
    required String over,
    required String name,
    required String detail,
    required Exercise? exercise,
    required Widget button,
  }) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return Stack(
      children: [
        const Positioned(right: -128, top: 56, height: 312, child: Bowls(0)),
        if (exercise != null)
          Positioned(
            top: 40,
            left: 80,
            right: 8,
            bottom: 80,
            child: ExcludeSemantics(child: ExerciseImage(pictureId(exercise), large: true)),
          ),
        // The figure fades into the floor the button stands on.
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: 168,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [c.bg.withValues(alpha: 0), c.bg],
                  stops: const [0, 0.6],
                ),
              ),
            ),
          ),
        ),
        // Text and button set the height, so large text makes the hero taller.
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: height, minWidth: double.infinity),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(over, style: text.labelLarge!.copyWith(color: c.dim)),
                    _GiantName(name),
                    const SizedBox(height: 8),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: MediaQuery.textScalerOf(context).scale(160)),
                      child: Text(detail, style: text.bodyMedium!.copyWith(color: c.dim)),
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

  /// Another routine: its name, and its figures standing on one floor.
  Widget _row(BuildContext context, Routine routine, _Data data) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final last = data.lastDone[routine.id];
    final pictures = [for (final e in routine.exercises.take(3)) pictureId(data.exercises[e.exerciseId]!)];
    return Ruled(
      minHeight: 128,
      onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => RoutinePage(routine.id))),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 96),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(routine.name, style: text.headlineSmall),
                    const SizedBox(height: 4),
                    Text(
                      last == null
                          ? plural(routine.exercises.length, 'exercise')
                          : 'Last done ${relativeDay(dayOf(last), DateTime.now(), inText: true)}',
                      style: text.bodySmall!.copyWith(color: c.dim),
                    ),
                  ],
                ),
              ),
            ),
            if (!isBigText(context))
              for (final id in pictures) SizedBox(width: 64, height: 88, child: ExerciseImage(id)),
          ],
        ),
      ),
    );
  }
}

/// The routine's name as large as it can be without breaking a word.
class _GiantName extends StatelessWidget {
  const _GiantName(this.name);
  final String name;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    // Already huge.
    maxScaleFactor: 1.3,
    child: LayoutBuilder(
      builder: (context, size) {
        final style = Theme.of(context).textTheme.displaySmall!;
        final scaler = MediaQuery.textScalerOf(context);
        var widest = 0.0;
        for (final word in name.split(' ')) {
          final painter = TextPainter(
            text: TextSpan(text: word, style: style),
            textDirection: TextDirection.ltr,
            textScaler: scaler,
          )..layout();
          widest = max(widest, painter.width);
          painter.dispose();
        }
        // A little room to spare, as the lean reaches past the measured width.
        final fit = min(1.0, (size.maxWidth - 8) / widest);
        return Text(
          name,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: style.copyWith(fontSize: style.fontSize! * fit, letterSpacing: style.letterSpacing! * fit),
        );
      },
    ),
  );
}
