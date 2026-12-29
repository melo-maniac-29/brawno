import 'dart:math';

import 'package:fit_app/workout/open_workout.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/first/setup_page.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dialogs.dart';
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

  /// The routine the running workout came from.
  int? activeRoutine,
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
      // Long-press to drag; a screen reader gets "Move up" and "Move down".
      return ReorderableListView.builder(
        header: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Brand(),
            active != null ? _running(context, active) : _next(context, next!, data.exercises),
            _myRoutines(context),
          ],
        ),
        itemCount: others.length,
        itemBuilder: (context, i) => KeyedSubtree(key: ValueKey(others[i].id), child: _row(context, others[i], data)),
        onReorderItem: (from, to) => _move(data.routines, others[from], others[to]),
        proxyDecorator: (child, _, _) => Material(color: context.colors.up, child: child),
        footer: const SizedBox(height: 24),
      );
    },
  );

  Widget _myRoutines(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
    child: SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        children: [
          Semantics(header: true, child: Text('My routines', style: Theme.of(context).textTheme.titleSmall)),
          SideButton('New', _newRoutine, semanticLabel: 'New routine', leading: Icons.add),
        ],
      ),
    ),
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

  Widget _next(BuildContext context, Routine next, Map<String, Exercise> exercises) => _hero(
    context,
    over: 'Next in your plan',
    name: next.name,
    detail: routineSummary(next),
    exercise: exercises[next.exercises.firstOrNull?.exerciseId],
    buttons: [
      MainButton('Start ${next.name}', () => _workout(routineId: next.id), icon: Icons.play_arrow),
      const SizedBox(height: 8),
      SideButton('Start empty workout', _workout, leading: Icons.add),
    ],
  );

  Widget _running(BuildContext context, Workout active) {
    final sets = [for (final e in active.exercises) ...e.sets];
    final current =
        active.exercises.where((e) => e.sets.any((s) => s.id == active.currentSet)).firstOrNull ??
        active.exercises.firstOrNull;
    return _hero(
      context,
      over: 'Running',
      name: active.name,
      detail: '${sets.where((s) => s.doneAtMs != null).length} of ${plural(sets.length, 'set')} done',
      exercise: current?.exercise,
      buttons: [MainButton('Continue ${active.name}', _workout, icon: Icons.play_arrow)],
    );
  }

  /// The routine's name beside its first exercise, and the buttons that start it.
  Widget _hero(
    BuildContext context, {
    required String over,
    required String name,
    required String detail,
    required Exercise? exercise,
    required List<Widget> buttons,
  }) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(over, style: text.bodyMedium!.copyWith(color: c.dim)),
        _GiantName(name),
        const SizedBox(height: 8),
        Text(detail, style: text.bodyMedium!.copyWith(color: c.dim)),
      ],
    );
    final picture = exercise == null
        ? null
        : SizedBox(
            width: 128,
            height: 128,
            child: ExcludeSemantics(child: ExerciseImage(pictureId(exercise), large: true)),
          );
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Large text needs the whole width, so the picture goes under it.
          if (picture == null)
            words
          else if (isBigText(context)) ...[
            words,
            Center(child: picture),
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              spacing: 8,
              children: [
                Expanded(child: words),
                picture,
              ],
            ),
          const SizedBox(height: 16),
          ...buttons,
        ],
      ),
    );
  }

  /// Another routine: what is in it, and its own start.
  Widget _row(BuildContext context, Routine routine, _Data data) {
    final text = Theme.of(context).textTheme;
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(routine.name, style: text.headlineSmall),
        const SizedBox(height: 4),
        Text(
          routine.exercises.isEmpty
              ? 'No exercises'
              : [for (final e in routine.exercises) data.exercises[e.exerciseId]!.name].join(', '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: text.bodySmall!.copyWith(color: context.colors.dim),
        ),
      ],
    );
    final start = SideButton('Start', () => _workout(routineId: routine.id), semanticLabel: 'Start ${routine.name}');
    return Ruled(
      minHeight: 88,
      onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => RoutinePage(routine.id))),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: isBigText(context)
            ? Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [words, start])
            : Row(
                spacing: 16,
                children: [
                  Expanded(child: words),
                  start,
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
        final style = Theme.of(context).textTheme.displaySmall!.copyWith(fontSize: 56, letterSpacing: -2.5);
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
