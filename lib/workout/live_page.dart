import 'dart:async';

import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/library/exercise_picker.dart';
import 'package:fit_app/library/player_view.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/finish_page.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/rest_dock.dart';
import 'package:fit_app/workout/set_dock.dart';
import 'package:fit_app/workout/swap_sheet.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the live workout. Starts one first if none is running: from [routineId], or empty.
Future<void> openWorkout(BuildContext context, {int? routineId}) async {
  final model = live;
  if (model.pageOpen) return;
  model.pageOpen = true;
  try {
    final wasRunning = model.workout != null;
    if (!wasRunning && !await model.start(routineId)) {
      // It may be running already without this app knowing.
      await model.load();
      if (model.workout == null) {
        if (context.mounted) showError(context);
        return;
      }
    }
    if (!context.mounted) return;
    if (wasRunning && routineId != null) model.error = 'A workout is already running. Finish it first.';
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const LivePage()));
  } finally {
    model.pageOpen = false;
  }
}

/// Says what went wrong, once.
void showError(BuildContext context) {
  final message = live.error;
  if (message == null) return;
  live.error = null;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

/// A question before something is lost. True to go ahead.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String body,
  required String action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        scrollable: true,
        actions: [
          TextAction('Keep it', () => Navigator.pop(context, false)),
          const SizedBox(width: 16),
          TextAction(action, () => Navigator.pop(context, true), danger: true),
        ],
      ),
    ) ??
    false;

/// Rebuilds with the running workout, the settings and, twice a second, the clock.
class LiveBuilder extends StatefulWidget {
  const LiveBuilder({super.key, required this.builder});
  final WidgetBuilder builder;

  @override
  State<LiveBuilder> createState() => _LiveBuilderState();
}

class _LiveBuilderState extends State<LiveBuilder> {
  Timer? _clock;

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([live, settings]),
    builder: (context, _) {
      if (live.workout == null) {
        _clock?.cancel();
        _clock = null;
      } else {
        _clock ??= Timer.periodic(const Duration(milliseconds: 500), (_) => setState(() {}));
      }
      return widget.builder(context);
    },
  );
}

class LivePage extends StatefulWidget {
  const LivePage({super.key});

  @override
  State<LivePage> createState() => _LivePageState();
}

class _LivePageState extends State<LivePage> {
  final _model = live;
  var _awake = false;
  var _openingFinish = false;
  int? _shownExercise;
  final _currentKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _model.addListener(_report);
    if (settings.value.keepAwake) {
      _awake = true;
      _keepAwake(true);
    }
    _report();
  }

  @override
  void dispose() {
    _model.removeListener(_report);
    if (_awake) _keepAwake(false);
    super.dispose();
  }

  Future<void> _keepAwake(bool on) async {
    try {
      await _model.keepScreenOn(on);
    } catch (e) {
      _model.error = 'The screen could not be kept awake: ${plainError(e)}';
      _report();
    }
  }

  void _report() {
    if (_model.error == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) showError(context);
    });
  }

  /// Brings the exercise into view when the workout moves on to another one.
  void _follow(int? exerciseId) {
    if (exerciseId == _shownExercise) return;
    final first = _shownExercise == null;
    _shownExercise = exerciseId;
    if (exerciseId == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _currentKey.currentContext;
      if (target == null) return;
      Scrollable.ensureVisible(
        target,
        duration: first || MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 250),
      );
    });
  }

  Future<void> _finish() async {
    if (_openingFinish) return;
    _openingFinish = true;
    final check = await _model.finishCheck();
    if (check != null && mounted) {
      await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => FinishPage(check, _model.now())));
    }
    _openingFinish = false;
  }

  Future<void> _addExercises() async {
    final ids = await pickExercises(context);
    if (ids.isNotEmpty) await _model.addExercises(ids);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: LiveBuilder(
        builder: (context) {
          final workout = _model.workout;
          if (workout == null) return const SizedBox();
          final current = _model.current;
          final shown =
              workout.exercises.where((e) => e.id == _model.openedExercise).firstOrNull ??
              current?.$1 ??
              workout.exercises.firstOrNull;
          _follow(shown?.id);
          return LayoutBuilder(
            builder: (context, size) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _TopBar(workout, _model.elapsed, _finish),
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, e) in workout.exercises.indexed)
                          if (e.id == shown?.id)
                            _CurrentExercise(e, key: _currentKey, first: i == 0)
                          else
                            _OtherExercise(e),
                        _Line(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: TextAction('Add exercise', _addExercises),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                // With very large text the dock may scroll rather than push the page off the screen.
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: size.maxHeight * 0.75),
                  child: SingleChildScrollView(reverse: true, child: _dock(current)),
                ),
              ],
            ),
          );
        },
      ),
    ),
  );

  Widget _dock((WorkoutExercise, int)? current) {
    final workout = _model.workout!;
    final rest = workout.rest;
    final left = _model.restLeft;
    final allDone =
        workout.exercises.any((e) => e.sets.isNotEmpty) &&
        workout.exercises.every((e) => e.sets.every((s) => s.doneAtMs != null));

    final (Object key, Widget dock) = switch (current) {
      _ when rest != null && left != null => ('rest', RestDock(rest, left)),
      _ when allDone && (current == null || _model.editing != workout.currentSet) => (
        'finish',
        DockPanel(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Text(
                  'All sets done in ${formatClock(_model.elapsed)}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              MainButton('Finish workout', _finish),
            ],
          ),
        ),
      ),
      (final e, final i) => ('set ${e.sets[i].id}', SetDock(e, i)),
      null => ('empty', DockPanel(child: MainButton('Add exercise', _addExercises))),
    };
    return Settle(key: ValueKey(key), child: dock);
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar(this.workout, this.elapsed, this.onFinish);
  final Workout workout;
  final Duration elapsed;
  final VoidCallback onFinish;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
    child: Row(
      children: [
        Expanded(
          child: Text.rich(
            TextSpan(
              text: workout.name,
              children: [
                TextSpan(
                  text: ' ${formatClock(elapsed)}',
                  style: Theme.of(context).textTheme.bodyMedium!.copyWith(color: context.colors.dim),
                ),
              ],
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        const SizedBox(width: 12),
        TextAction('Finish', onFinish),
      ],
    ),
  );
}

/// A row of the page with a line above it.
class _Line extends StatelessWidget {
  const _Line({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border(top: BorderSide(color: context.colors.line)),
    ),
    child: Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: child),
  );
}

class _OtherExercise extends StatelessWidget {
  const _OtherExercise(this.row);
  final WorkoutExercise row;

  String get _progress {
    final sets = row.sets;
    final done = sets.where((s) => s.doneAtMs != null).length;
    if (sets.isEmpty) return 'No sets';
    if (done == sets.length) return 'Done';
    if (done > 0) return '$done of ${sets.length} sets done';
    final count = sets.length == 1 ? '1 set' : '${sets.length} sets';
    final last = [for (final s in sets) ?s.previous?.weightGrams];
    if (last.isEmpty) return count;
    final heaviest = last.reduce((a, b) => a > b ? a : b);
    final amount = Amount(row.exercise, Field.weight);
    return '$count, last time ${amount.text(heaviest)} ${amount.unit}';
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return InkWell(
      onTap: () => live.open(row),
      child: _Line(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 80),
          child: Row(
            children: [
              SizedBox(width: 72, height: 68, child: ExerciseImage(row.exercise.id)),
              const SizedBox(width: 14),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(row.exercise.name, style: text.titleMedium),
                      Text(_progress, style: text.bodyMedium!.copyWith(color: context.colors.dim)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CurrentExercise extends StatelessWidget {
  const _CurrentExercise(this.row, {super.key, required this.first});
  final WorkoutExercise row;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final exercise = row.exercise;
    final swappable = row.sets.isEmpty || row.sets.any((s) => s.doneAtMs == null);
    // Very large text needs the whole width for the name.
    final stacked = MediaQuery.textScalerOf(context).scale(10) > 13;

    final name = Text(exercise.name, style: text.headlineSmall);
    final actions = Wrap(
      spacing: 20,
      children: [
        if (swappable) TextAction('Swap', () => showSwapSheet(context, row)),
        TextAction('Form', () => openExercise(context, exercise.id)),
        TextAction('More', () => _more(context)),
      ],
    );
    final figure = Semantics(
      button: true,
      label: 'See good form for ${exercise.name}',
      excludeSemantics: true,
      onTap: () => openExercise(context, exercise.id),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => openExercise(context, exercise.id),
        child: SizedBox(
          width: 176,
          height: 160,
          child: _Figure(exercise, key: ValueKey(exercise.id), resting: live.restLeft != null),
        ),
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        border: first ? null : Border(top: BorderSide(color: c.line)),
      ),
      child: Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 14, 0),
              child: stacked
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        name,
                        Align(alignment: Alignment.centerRight, child: figure),
                        actions,
                      ],
                    )
                  : IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 160),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [name, actions],
                              ),
                            ),
                          ),
                          figure,
                        ],
                      ),
                    ),
            ),
            if (row.notes.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: Text(row.notes, style: text.bodyMedium!.copyWith(color: c.dim)),
              ),
            const _SetColumns(
              number: SizedBox(),
              last: _Cell('Last time', heading: true),
              today: _Cell('Today', heading: true),
              tick: SizedBox(height: 26),
            ),
            for (final (i, set) in row.sets.indexed) _SetRow(row, i, current: set.id == live.workout!.currentSet),
            Padding(
              padding: const EdgeInsets.only(left: 48),
              child: Align(alignment: Alignment.centerLeft, child: TextAction('Add set', () => live.addSet(row.id))),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _more(BuildContext context) async {
    final exercises = live.workout!.exercises;
    final at = exercises.indexWhere((e) => e.id == row.id);
    final selected = row.sets.indexWhere((s) => s.id == live.workout!.currentSet);
    final number = selected >= 0 ? selected : row.sets.length - 1;
    final choice = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (label, show, danger) in [
              ('Move up', at > 0, false),
              ('Move down', at < exercises.length - 1, false),
              ('Replace exercise', true, false),
              ('Remove set ${number + 1}', number >= 0, true),
              ('Remove exercise', true, true),
              ('Cancel', true, false),
            ])
              if (show) TextAction(label, () => Navigator.pop(context, label), danger: danger),
          ],
        ),
      ),
    );
    if (choice == null || !context.mounted) return;
    switch (choice) {
      case 'Move up':
        await live.move(row.id, -1);
      case 'Move down':
        await live.move(row.id, 1);
      case 'Replace exercise':
        final picked = await pickExercises(context, single: true);
        if (picked.isNotEmpty) await live.replace(row.id, picked.first);
      case 'Remove exercise':
        final done = row.sets.where((s) => s.doneAtMs != null).length;
        if (done > 0 &&
            !await confirm(
              context,
              title: 'Remove ${row.exercise.name}?',
              body: done == 1 ? 'Its 1 done set is lost.' : 'Its $done done sets are lost.',
              action: 'Remove',
            )) {
          return;
        }
        await live.removeExercise(row.id);
      case 'Cancel':
        break;
      default:
        final set = row.sets[number];
        if (set.doneAtMs != null &&
            !await confirm(context, title: 'Remove set ${number + 1}?', body: 'It is done.', action: 'Remove')) {
          return;
        }
        await live.removeSet(set.id);
    }
  }
}

/// The set table: number, last time, today, done.
class _SetColumns extends StatelessWidget {
  const _SetColumns({required this.number, required this.last, required this.today, required this.tick, this.onTap});
  final Widget number, last, today, tick;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 10),
    child: Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.only(left: 20),
              child: Row(
                children: [
                  SizedBox(width: 28, child: number),
                  Expanded(child: last),
                  Expanded(child: today),
                ],
              ),
            ),
          ),
        ),
        SizedBox(width: 48, child: tick),
      ],
    ),
  );
}

class _Cell extends StatelessWidget {
  const _Cell(this.text, {this.heading = false, this.dim = false});
  final String text;
  final bool heading, dim;

  @override
  Widget build(BuildContext context) {
    final styles = Theme.of(context).textTheme;
    final color = context.colors.dim;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(
          text,
          style: heading
              ? styles.labelMedium!.copyWith(color: color)
              : dim
              ? DefaultTextStyle.of(context).style.copyWith(color: color, fontWeight: FontWeight.w400)
              : null,
        ),
      ),
    );
  }
}

class _SetRow extends StatelessWidget {
  const _SetRow(this.row, this.index, {required this.current});
  final WorkoutExercise row;
  final int index;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final set = row.sets[index];
    final done = set.doneAtMs != null;
    final (mark, kind) = switch (set.setType) {
      SetType.normal => ('${index + 1}', ''),
      SetType.warmUp => ('W', ', warm-up'),
      SetType.drop => ('D', ', drop set'),
      SetType.failure => ('F', ', to failure'),
    };
    void toggle() => done ? live.undo(set.id) : live.complete(set.id);

    return ColoredBox(
      color: current ? c.up : Colors.transparent,
      child: DefaultTextStyle.merge(
        style: TextStyle(fontWeight: current ? FontWeight.w700 : FontWeight.w400),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: _SetColumns(
            // Selecting ends a rest, so the set already being rested for is left alone.
            onTap: current && !done ? null : () => live.select(set.id),
            number: SizedBox(
              height: 48,
              child: Align(alignment: Alignment.centerLeft, child: _Cell(mark, dim: true)),
            ),
            last: _Cell(describeValues(row.exercise, set.previous), dim: true),
            today: _Cell(describeValues(row.exercise, set.values)),
            tick: Semantics(
              button: true,
              label: 'Set ${index + 1}$kind ${done ? 'done, tap to undo' : 'not done'}',
              excludeSemantics: true,
              onTap: toggle,
              child: InkResponse(
                onTap: toggle,
                child: SizedBox.square(
                  dimension: 48,
                  child: Icon(done ? Icons.check_circle : Icons.circle_outlined, color: done ? c.ink : c.dim),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The current exercise in 3D. A still or loop stands in until the files are
/// there, when offline, and when the phone asks for less motion.
class _Figure extends StatefulWidget {
  const _Figure(this.exercise, {super.key, required this.resting});
  final Exercise exercise;
  final bool resting;

  @override
  State<_Figure> createState() => _FigureState();
}

class _FigureState extends State<_Figure> {
  ScrollPosition? _scroll;
  var _onScreen = true;
  var _asked = false;
  var _downloaded = false;
  var _ready = false;
  var _failed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context)?.position;
    if (position != _scroll) {
      _scroll?.removeListener(_check);
      _scroll = position?..addListener(_check);
    }
    _download();
  }

  @override
  void dispose() {
    _scroll?.removeListener(_check);
    super.dispose();
  }

  Future<void> _download() async {
    final clip = widget.exercise.clipId;
    if (_asked || clip == null || MediaQuery.disableAnimationsOf(context)) return;
    _asked = true;
    try {
      await clips.ensure(clip, female: settings.value.femaleBody);
      if (mounted) setState(() => _downloaded = true);
    } catch (e) {
      // Offline, usually. The picture stays and nothing is blocked.
      debugPrint('3D files for $clip: $e');
    }
  }

  void _check() {
    if (!mounted) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.attached) return;
    final view = Scrollable.of(context).context.findRenderObject() as RenderBox;
    final here = box.localToGlobal(Offset.zero) & box.size;
    final onScreen = here.overlaps(view.localToGlobal(Offset.zero) & view.size);
    if (onScreen != _onScreen) setState(() => _onScreen = onScreen);
  }

  @override
  Widget build(BuildContext context) {
    final still = Align(
      alignment: Alignment.bottomRight,
      child: ExerciseImage(widget.exercise.id, moving: !_downloaded || _failed),
    );
    if (!_downloaded || _failed || MediaQuery.disableAnimationsOf(context)) return still;
    return Stack(
      fit: StackFit.expand,
      children: [
        PlayerView(
          folder: clips.folder.path,
          exercise: widget.exercise.clipId!,
          dark: Theme.of(context).brightness == Brightness.dark,
          female: settings.value.femaleBody,
          paused: widget.resting || !_onScreen,
          onReady: () => setState(() => _ready = true),
          onError: (message) {
            debugPrint('3D player: $message');
            setState(() => _failed = true);
          },
        ),
        if (!_ready) ColoredBox(color: context.colors.bg, child: still),
      ],
    );
  }
}

/// The bar above the tabs while a workout is running. Nothing is discarded from here.
class RunningBar extends StatelessWidget {
  const RunningBar({super.key});

  @override
  Widget build(BuildContext context) => LiveBuilder(
    builder: (context) {
      final workout = live.workout;
      if (workout == null) return const SizedBox();
      final c = context.colors;
      final text = Theme.of(context).textTheme;
      final left = live.restLeft;
      final exercise = live.current?.$1.exercise.name;
      return Semantics(
        button: true,
        hint: 'Opens the workout',
        child: Material(
          color: c.up,
          child: InkWell(
            onTap: () => openWorkout(context),
            child: Container(
              constraints: const BoxConstraints(minHeight: 56),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: c.line)),
              ),
              // A bar, not a page: very large text would hide the tab above it.
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.4,
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${workout.name} ${formatClock(live.elapsed)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.titleSmall,
                          ),
                          if (exercise != null)
                            Text(
                              exercise,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.bodySmall!.copyWith(color: c.dim),
                            ),
                        ],
                      ),
                    ),
                    if (left != null) ...[
                      const SizedBox(width: 12),
                      Text(
                        'Rest ${formatClock(Duration(seconds: (left.inMilliseconds / 1000).ceil()))}',
                        style: text.titleSmall!.copyWith(color: c.hotText),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
