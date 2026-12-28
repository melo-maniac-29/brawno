import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_picker.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/shapes.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/finish_page.dart';
import 'package:fit_app/workout/live_exercises.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/open_workout.dart';
import 'package:fit_app/workout/rest_dock.dart';
import 'package:fit_app/workout/set_dock.dart';
import 'package:material_ui/material_ui.dart';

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
      _model.error = 'The screen could not be kept awake: ${errorText(e)}';
      _report();
    }
  }

  void _report() {
    if (_model.error == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) showLiveError(context);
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
                _Header(workout, _model.elapsed, _finish),
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, e) in workout.exercises.indexed)
                          if (e.id == shown?.id)
                            CurrentExercise(e, key: _currentKey, first: i == 0)
                          else
                            OtherExercise(e),
                        Ruled(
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
                padding: const EdgeInsets.only(bottom: 16),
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

class _Header extends StatelessWidget {
  const _Header(this.workout, this.elapsed, this.onFinish);
  final Workout workout;
  final Duration elapsed;
  final VoidCallback onFinish;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sets = [
      for (final e in workout.exercises) [for (final s in e.sets) s.doneAtMs != null],
    ];
    (int, int)? current;
    for (final (i, e) in workout.exercises.indexed) {
      final at = e.sets.indexWhere((s) => s.id == workout.currentSet);
      if (at >= 0) current = (i, at);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
          child: Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    text: workout.name,
                    children: [
                      TextSpan(
                        text: ' ${formatClock(elapsed)}',
                        style: text.titleMedium!.copyWith(fontWeight: FontWeight.w400, color: context.colors.dim),
                      ),
                    ],
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: text.headlineSmall,
                ),
              ),
              const SizedBox(width: 16),
              TextAction('Finish', onFinish, end: true),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: SetStripes(sets, current: current),
        ),
      ],
    );
  }
}
