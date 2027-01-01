import 'dart:async';
import 'dart:math';

import 'package:fit_app/app.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/workout/rest_alert.dart';
import 'package:fit_app/workout/set_words.dart';
import 'package:fit_app/workout/set_name.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// The running workout, shared by the live page, the finish page and the bar above the tabs.
var live = LiveModel();

/// How long taps are ignored once a page changes on its own, or one over it goes, so that a finger
/// on its way does nothing it did not aim at.
const settleTime = Duration(milliseconds: 600);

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

  /// The set one was on before going back to a done one.
  int? _was;

  /// An exercise without sets that the user opened. Screen state only.
  int? openedExercise;

  /// When the running workout ends if it is saved now: one left a while ago ended with its last set,
  /// and none ends before its last set, also when the clock has been set back since.
  int get endsAtMs => recent ? max(now(), lastActiveMs) : lastActiveMs;

  /// Whether a workout runs that was in hand lately: begun, or a set of it done, within three hours.
  bool get recent {
    final running = workout;
    if (running == null) return false;
    return now() - lastActiveMs < const Duration(hours: 3).inMilliseconds;
  }

  /// When the running workout was last in hand: begun, or a set of it done.
  int get lastActiveMs {
    final running = workout!;
    var last = running.startedMs;
    for (final row in running.exercises) {
      for (final set in row.sets) {
        if (set.doneAtMs case final done? when done > last) last = done;
      }
    }
    return last;
  }

  /// The set "Undo" would take back: the one just done, until something else is tapped.
  int? undoable;

  /// The end of the rest or hold that was seen running, so it is told once when it is over.
  int? _awaited;

  /// Whether the live page is showing, so it cannot be opened twice.
  var pageOpen = false;

  /// Whether the page that saves the workout is, so that two taps open one.
  var finishOpen = false;

  Future<void>? _last;
  Future<void>? _alerts;
  (int, String, String, bool, String?)? _wanted;
  var _synced = false;

  /// Time left to rest, or null when not resting. Counted from the end time, so
  /// it stays right after the app was away. Never more than all of it, whatever the clock did.
  Duration? get restLeft {
    final rest = workout?.rest;
    if (rest == null) return null;
    final left = min(rest.endsAtMs - now(), rest.fullS * 1000);
    return left > 0 ? Duration(milliseconds: left) : null;
  }

  /// Time left of what is being held, never less than none. Null when nothing is held.
  Duration? get holdLeft {
    final hold = workout?.hold;
    return hold == null ? null : Duration(milliseconds: (hold.endsAtMs - now()).clamp(0, hold.fullS * 1000));
  }

  /// Whether a rest or a hold is being set right after the clock was put back.
  var _rewinding = false;

  /// With the clock put back the end is further off than all of it: it is counted from now again,
  /// so that it goes on counting and the alert is where the page says.
  Future<void> _rewind() async {
    final rest = workout?.rest, hold = workout?.hold;
    final late = rest != null
        ? rest.endsAtMs - now() > rest.fullS * 1000
        : hold != null && hold.endsAtMs - now() > hold.fullS * 1000;
    if (_rewinding || !late) return;
    _rewinding = true;
    await (rest != null ? changeRest(0) : startHold(hold!.setId, secondSide: hold.secondSide));
    _rewinding = false;
  }

  /// Vibrates twice as a rest or a hold runs out, also with alerts off. Asked by whatever draws the clock.
  void ring() {
    unawaited(_rewind());
    final end = (workout?.rest?.endsAtMs ?? workout?.hold?.endsAtMs)?.toInt();
    if (end == null) return;
    if (end > now()) {
      _awaited = end;
    } else if (_awaited == end) {
      _awaited = null;
      // Not for one that ran out while nobody looked.
      if (now() - end > 2000) return;
      unawaited(HapticFeedback.vibrate());
      // Two of 200 ms, 150 apart.
      Timer(const Duration(milliseconds: 350), HapticFeedback.vibrate);
    }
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

  /// With [keepUndo] the change is about the set just done, or its rest, which "Undo" still
  /// takes back.
  Future<bool> _change(Future<Workout?> Function() call, {bool keepUndo = false}) => _queue(() async {
    if (!keepUndo) undoable = null;
    _take(await call());
  });

  /// Something else than "Undo" was tapped.
  void touched() {
    if (undoable == null) return;
    undoable = null;
    notifyListeners();
  }

  void _take(Workout? changed) {
    workout = changed;
    if (changed == null) editing = openedExercise = undoable = null;
    _syncAlert();
    notifyListeners();
  }

  void _report(String message) {
    error = message;
    notifyListeners();
  }

  var _watching = false;

  /// Whether the workout page is in front, where it says itself that a rest is over, so the
  /// phone need not drop its banner over it.
  void watch(bool watching) {
    if (watching == _watching) return;
    _watching = watching;
    // Only an alert still waiting is moved; one that rang is left alone.
    if (_wanted case final wanted? when wanted.$1 > now()) _syncAlert();
  }

  /// Makes the phone's alert match the rest or the hold in [workout].
  void _syncAlert() {
    final rest = workout?.rest, hold = workout?.hold;
    final end = (rest?.endsAtMs ?? hold?.endsAtMs)?.toInt();
    final wanted = end == null || end <= now() || settings.value.noAlerts
        ? null
        : (end, rest == null ? 'Time is up' : 'Rest is over', _nextUp(), _watching, rest == null ? null : _onClock());
    if (_synced && wanted == _wanted) return;
    _synced = true;
    _wanted = wanted;
    // Kept in order, and apart from the changes: the phone may be slow to answer.
    final before = _alerts;
    _alerts = () async {
      if (before != null) await before;
      try {
        if (wanted == null) {
          await _alert.cancel();
        } else if (await _alert.allowed()) {
          await _alert.schedule(wanted.$1, wanted.$3, title: wanted.$2, quiet: wanted.$4, clock: wanted.$5);
        }
      } catch (e) {
        _report('The rest alert could not be set: ${errorText(e)}');
      }
    }();
  }

  /// Whether to ask if the phone should tell when a rest is over: it cannot yet, and nobody said no.
  Future<bool> shouldAskAlerts() async {
    try {
      return !settings.value.noAlerts && !await _alert.allowed();
    } catch (e) {
      _report('The rest alert could not be set: ${errorText(e)}');
      return false;
    }
  }

  /// Whether the alert at the end of a rest is on.
  Future<bool> alertsOn() async => !settings.value.noAlerts && await _alert.allowed();

  /// Whether Android lets the app post notifications at all, and asking it to.
  Future<bool> mayAlert() => _alert.allowed();
  Future<bool> askToAlert() => _alert.ask();

  /// The person wants the alert, or not. Android is asked when they do; a no from
  /// either is kept until it is turned on in Settings. False if it stays off.
  Future<bool> setAlerts(bool on) async {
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

  /// What the alert names: also while a done set is being corrected, the one to go back to.
  String _nextUp() {
    final found = (editing == null ? null : _find(_was)) ?? current;
    if (found == null) return 'Time for the next set';
    final (row, at) = found;
    final set = setName(row.sets, at).toLowerCase();
    final name = headingName(workout!, row.exercise);
    return set.isEmpty ? name : '$name, $set';
  }

  /// Beside the time left on the lock screen: the next set and its numbers.
  String _onClock() {
    final found = (editing == null ? null : _find(_was)) ?? current;
    if (found == null) return _nextUp();
    final line = setLine(found.$1.exercise, found.$1.sets[found.$2].values);
    return line.isEmpty ? _nextUp() : '${_nextUp()}: $line';
  }

  /// Every alert asked for so far is with the phone.
  Future<void> alertsSet() async => _alerts;

  /// Reads the running workout, if there is one.
  Future<bool> load() => _change(store.activeWorkout);

  Future<bool> start(int? routineId) => _begin(() => store.startWorkout(routineId: routineId, nowMs: now()));

  /// The same with less to lift, for a day after a break.
  Future<bool> startLighter(int routineId) => _begin(() => store.startLighter(routineId: routineId, nowMs: now()));

  /// Only its first exercises, for a day with less time.
  Future<bool> startShorter(int routineId, {required bool lighter}) =>
      _begin(() => store.startShorter(routineId: routineId, lighter: lighter, nowMs: now()));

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
  }, keepUndo: setId == undoable);

  Future<bool> complete(int setId) => _change(() async {
    final changed = await store.completeSet(setId: setId, nowMs: now());
    editing = openedExercise = null;
    undoable = setId;
    return changed;
  }, keepUndo: true);

  /// How the first set of a new exercise felt. The set just done can still be taken back.
  Future<bool> firstFeel(int exerciseId, Feel feel) =>
      _change(() => store.firstFeel(workoutExerciseId: exerciseId, feel: feel), keepUndo: true);

  Future<bool> undo(int setId) => _change(() async {
    final changed = await store.undoSet(setId: setId);
    editing = openedExercise = null;
    return changed;
  });

  /// Jumps to a set.
  Future<bool> select(int setId) => _change(() {
    if (editing == null) _was = workout?.currentSet;
    editing = setById(setId)?.doneAtMs == null ? null : setId;
    openedExercise = null;
    return store.selectSet(setId: setId);
  });

  /// Leaves a done set and goes back to where one was. A rest goes on.
  Future<bool> stopEditing() {
    editing = null;
    return _change(() => store.leaveDoneSet(back: _was));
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

  Future<bool> changeRest(int seconds) =>
      _change(() => store.changeRest(deltaS: seconds, nowMs: now()), keepUndo: true);

  Future<bool> skipRest() => _change(store.skipRest, keepUndo: true);

  /// Leaves the warm-up or the stretch out for today, or brings it back.
  Future<bool> skipPart(Section section, {required bool skipped}) => _change(() {
    openedExercise = editing = null;
    return store.skipPart(section: section, skipped: skipped);
  });

  /// The same for one exercise.
  Future<bool> skipExercise(int exerciseId, {required bool skipped}) => _change(() {
    openedExercise = editing = null;
    return store.skipExercise(workoutExerciseId: exerciseId, skipped: skipped);
  });

  Future<bool> startHold(int setId, {bool secondSide = false}) =>
      _change(() => store.startHold(setId: setId, secondSide: secondSide, nowMs: now()));

  Future<bool> stopHold() => _change(store.stopHold);

  Future<bool> setNote(int exerciseId, String note) =>
      _change(() => store.setNote(workoutExerciseId: exerciseId, note: note));

  /// Takes the note away for good: earlier ones do not come along either.
  Future<bool> clearNote(int exerciseId) => _change(() => store.clearNote(workoutExerciseId: exerciseId));

  /// The weight for the sets of one type that have none yet: a warm-up's says nothing of the others.
  Future<bool> chooseWeight(int exerciseId, SetType type, int grams) => _change(() async {
    var changed = workout!;
    for (final set in changed.exercises.firstWhere((e) => e.id == exerciseId).sets) {
      final values = set.values;
      if (set.setType != type || set.doneAtMs != null || values.weightGrams != null) continue;
      changed = await store.setValues(
        setId: set.id,
        values: Values(weightGrams: grams, reps: values.reps, durationS: values.durationS, distanceM: values.distanceM),
      );
    }
    return changed;
  });

  Future<bool> addExercises(List<String> ids) => _change(() => store.addExercises(exerciseIds: ids));

  Future<bool> removeExercise(int exerciseId) => _change(() => store.removeExercise(workoutExerciseId: exerciseId));

  /// Moves an exercise [by] places up (negative) or down.
  Future<bool> move(int exerciseId, int by) => _change(() async {
    final from = workout!.exercises.indexWhere((e) => e.id == exerciseId);
    final to = (from + by).clamp(0, workout!.exercises.length - 1);
    return store.moveExercise(workoutExerciseId: exerciseId, toIndex: to);
  });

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
