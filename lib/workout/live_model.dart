import 'package:fit_app/app.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/workout/rest_alert.dart';
import 'package:flutter/foundation.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// The running workout, shared by the live page, the finish page and the bar above the tabs.
var live = LiveModel();

/// The only caller of the core functions that read or change the running workout.
///
/// Changes run one at a time, in the order they were asked for, and [workout] is
/// always what the core returned.
class LiveModel extends ChangeNotifier {
  LiveModel({RestAlert? alert, int Function()? now, Future<void> Function(bool on)? keepScreenOn})
    : _alert = alert ?? NotificationRestAlert(),
      now = now ?? (() => DateTime.now().millisecondsSinceEpoch),
      keepScreenOn = keepScreenOn ?? ((on) => WakelockPlus.toggle(enable: on));

  final RestAlert _alert;

  /// The time in epoch milliseconds.
  final int Function() now;
  final Future<void> Function(bool on) keepScreenOn;

  Workout? workout;

  /// The last thing that went wrong, until a screen has shown it.
  String? error;

  /// A done set the user went back to. Screen state only.
  int? editing;

  /// An exercise without sets that the user opened. Screen state only.
  int? openedExercise;

  /// The timer of a warm-up or stretch set: the set, and when it runs out. Screen state only.
  (int, int)? countdown;

  /// What was typed on the finish page, kept while the workout runs.
  String? draftName, draftNotes;

  /// Whether a rest is running and the person has not yet said if they want to hear it end.
  var askAlerts = false;

  /// Whether the live page is showing, so it cannot be opened twice.
  var pageOpen = false;

  Future<void>? _last;
  Future<void>? _alerts;
  (int, String)? _wanted;
  var _synced = false;

  /// Time left to rest, or null when not resting. Counted from the end time, so
  /// it stays right after the app was away.
  Duration? get restLeft {
    final rest = workout?.rest;
    if (rest == null) return null;
    final left = rest.endsAtMs - now();
    return left > 0 ? Duration(milliseconds: left) : null;
  }

  Duration get elapsed => Duration(milliseconds: now() - (workout?.startedMs ?? now()));

  /// The exercise and position of the current set.
  (WorkoutExercise, int)? get current => _find(workout?.currentSet);

  (WorkoutExercise, int)? _find(int? setId) {
    for (final e in workout?.exercises ?? const <WorkoutExercise>[]) {
      final i = e.sets.indexWhere((s) => s.id == setId);
      if (i >= 0) return (e, i);
    }
    return null;
  }

  WorkoutSet? setById(int id) {
    final found = _find(id);
    return found == null ? null : found.$1.sets[found.$2];
  }

  /// The set once every change asked for so far has been made.
  Future<WorkoutSet?> settledSet(int id) async {
    await _queue(() async {});
    return setById(id);
  }

  /// Runs [job] after everything asked for before it. False if it failed.
  Future<bool> _queue(Future<void> Function() job) {
    final before = _last;
    Future<bool> run() async {
      if (before != null) await before;
      try {
        await job();
        return true;
      } catch (e) {
        _report(errorText(e));
        return false;
      }
    }

    final result = run();
    _last = result;
    return result;
  }

  Future<bool> _change(Future<Workout?> Function() call) => _queue(() async {
    _take(await call());
  });

  void _take(Workout? changed) {
    workout = changed;
    if (changed == null) {
      editing = openedExercise = null;
      countdown = null;
      draftName = draftNotes = null;
    }
    _syncAlert();
    notifyListeners();
  }

  void _report(String message) {
    error = message;
    notifyListeners();
  }

  /// Makes the phone's alert match the rest in [workout].
  void _syncAlert() {
    final rest = workout?.rest;
    final wanted = rest == null || rest.endsAtMs <= now() || settings.value.noAlerts
        ? null
        : (rest.endsAtMs.toInt(), _nextUp());
    if (wanted == null) askAlerts = false;
    if (_synced && wanted == _wanted) return;
    _synced = true;
    _wanted = wanted;
    // Kept in order, and apart from the changes: a permission question must not hold them up.
    final before = _alerts;
    _alerts = () async {
      if (before != null) await before;
      try {
        if (wanted == null) {
          await _alert.cancel();
        } else if (await _alert.allowed()) {
          await _alert.schedule(wanted.$1, wanted.$2);
        } else if (wanted == _wanted) {
          // Not asked out of the blue: the page says what it is for first.
          askAlerts = true;
          notifyListeners();
        }
      } catch (e) {
        _report('The rest alert could not be set: ${errorText(e)}');
      }
    }();
  }

  /// Whether the alert at the end of a rest is on.
  Future<bool> alertsOn() async => !settings.value.noAlerts && await _alert.allowed();

  /// The person wants the alert, or not. Android is asked when they do; a no from
  /// either is kept until it is turned on in Settings. False if it stays off.
  Future<bool> setAlerts(bool on) async {
    askAlerts = false;
    notifyListeners();
    var allowed = false;
    try {
      allowed = on && (await _alert.allowed() || await _alert.ask());
      await changeSettings(settings.value.change(noAlerts: !allowed));
    } catch (e) {
      _report('The rest alert could not be set: ${errorText(e)}');
    }
    _synced = false;
    _syncAlert();
    return allowed;
  }

  String _nextUp() {
    final set = current;
    return set == null ? 'Time for the next set' : '${set.$1.exercise.name}, set ${set.$2 + 1}';
  }

  /// Reads the running workout, if there is one.
  Future<bool> load() => _change(store.activeWorkout);

  Future<bool> start(int? routineId) => _begin(() => store.startWorkout(routineId: routineId, nowMs: now()));

  /// The same with less to lift, for a day after a break.
  Future<bool> startLighter(int routineId) => _begin(() => store.startLighter(routineId: routineId, nowMs: now()));

  /// Starts a routine that is not among the saved ones.
  Future<bool> startUnsaved(Routine routine) => _begin(() => store.startUnsaved(routine: routine, nowMs: now()));

  /// Starts the finished workout [workoutId] over.
  Future<bool> startAgain(int workoutId) => _begin(() => store.repeatWorkout(workoutId: workoutId, nowMs: now()));

  Future<bool> _begin(Future<Workout> Function() call) async {
    final started = await _change(call);
    if (started) dataChanged.value++;
    return started;
  }

  /// [edit] gets the values as they are when its turn comes, so no tap is lost.
  Future<bool> setValues(int setId, Values Function(Values values) edit) => _change(() async {
    final set = setById(setId);
    return set == null ? workout : store.setValues(setId: setId, values: edit(set.values));
  });

  Future<bool> complete(int setId) => _change(() async {
    if (countdown?.$1 == setId) countdown = null;
    final changed = await store.completeSet(setId: setId, nowMs: now());
    editing = openedExercise = null;
    return changed;
  });

  Future<bool> undo(int setId) => _change(() async {
    final changed = await store.undoSet(setId: setId);
    editing = openedExercise = null;
    return changed;
  });

  /// Jumps to a set.
  Future<bool> select(int setId) => _change(() {
    editing = setById(setId)?.doneAtMs == null ? null : setId;
    openedExercise = null;
    return store.selectSet(setId: setId);
  });

  /// Leaves a done set and goes back to the first one still to do.
  Future<void> stopEditing() async {
    editing = null;
    for (final e in workout?.exercises ?? const <WorkoutExercise>[]) {
      for (final s in e.sets) {
        if (s.doneAtMs == null) {
          await select(s.id);
          return;
        }
      }
    }
    notifyListeners();
  }

  /// Jumps to an exercise: its first set still to do, or its last one.
  Future<void> open(WorkoutExercise exercise) async {
    if (exercise.sets.isEmpty) {
      openedExercise = exercise.id;
      notifyListeners();
      return;
    }
    await select(exercise.sets.firstWhere((s) => s.doneAtMs == null, orElse: () => exercise.sets.last).id);
  }

  Future<bool> addSet(int exerciseId) => _change(() => store.addSet(workoutExerciseId: exerciseId));

  Future<bool> removeSet(int setId) => _change(() => store.removeSet(setId: setId));

  Future<bool> changeRest(int seconds) => _change(() => store.changeRest(deltaS: seconds, nowMs: now()));

  Future<bool> skipRest() => _change(store.skipRest);

  /// Leaves the warm-up or the stretch out for today, or brings it back.
  Future<bool> skipPart(Section section, {required bool skipped}) => _change(() {
    openedExercise = editing = null;
    countdown = null;
    return store.skipPart(section: section, skipped: skipped);
  });

  Future<bool> addExercises(List<String> ids) => _change(() => store.addExercises(exerciseIds: ids));

  Future<bool> removeExercise(int exerciseId) => _change(() => store.removeExercise(workoutExerciseId: exerciseId));

  /// Moves an exercise [by] places up (negative) or down.
  Future<bool> move(int exerciseId, int by) => _change(() async {
    final from = workout!.exercises.indexWhere((e) => e.id == exerciseId);
    final to = (from + by).clamp(0, workout!.exercises.length - 1);
    return store.moveExercise(workoutExerciseId: exerciseId, toIndex: to);
  });

  Future<bool> replace(int exerciseId, String withId) =>
      _change(() => store.replaceExercise(workoutExerciseId: exerciseId, exerciseId: withId));

  /// For today only.
  Future<bool> swap(int exerciseId, String withId) =>
      _change(() => store.swapExercise(workoutExerciseId: exerciseId, exerciseId: withId));

  Future<FinishCheck?> finishCheck() async {
    FinishCheck? check;
    await _queue(() async => check = await store.finishCheck());
    return check;
  }

  Future<bool> finish({
    required String name,
    required String notes,
    required int endedMs,
    required bool updateRoutine,
  }) => _end(() => store.finishWorkout(name: name, notes: notes, endedMs: endedMs, updateRoutine: updateRoutine));

  /// Whether the workout now ending is thrown away, for those who listen.
  var discarding = false;

  Future<bool> discard() => _end(() async {
    discarding = true;
    await store.discardWorkout();
    return null;
  });

  Future<bool> _end(Future<Object?> Function() call) async {
    discarding = false;
    final ended = await _change(() async {
      // A second tap finds nothing left to end.
      if (workout != null) await call();
      return null;
    });
    if (ended) dataChanged.value++;
    return ended;
  }
}
