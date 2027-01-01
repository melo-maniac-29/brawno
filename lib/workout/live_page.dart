/// The running workout: which of its pages shows, and what their taps do.
library;

import 'dart:async';

import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_picker.dart';
import 'package:fit_app/library/model_view.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/team/together_page.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/alert_sheet.dart';
import 'package:fit_app/workout/amount.dart';
import 'package:fit_app/workout/clock_page.dart';
import 'package:fit_app/workout/edit_number.dart';
import 'package:fit_app/workout/end_page.dart';
import 'package:fit_app/workout/how_sheet.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/number_pad.dart';
import 'package:fit_app/workout/open_workout.dart';
import 'package:fit_app/workout/rest_page.dart';
import 'package:fit_app/workout/set_name.dart';
import 'package:fit_app/workout/set_page.dart';
import 'package:fit_app/workout/set_words.dart';
import 'package:fit_app/workout/sets_sheet.dart';
import 'package:fit_app/workout/swap_sheet.dart';
import 'package:fit_app/workout/workout_page.dart';
import 'package:fit_app/workout/workout_sheet.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class LivePage extends StatefulWidget {
  const LivePage({super.key});

  @override
  State<LivePage> createState() => _LivePageState();
}

class _LivePageState extends State<LivePage> implements WorkoutActions {
  final _model = live;
  var _awake = false;
  late final _app = AppLifecycleListener(onStateChange: (_) => _tellWatching());

  /// The rest last seen, by the set it follows, and whether it was made small to look elsewhere.
  int? _restSet;
  var _small = false;

  /// The rest last seen running, to tell when it ran out before one's eyes.
  int? _resting;
  var _blocked = false;
  Timer? _unblock;

  /// The set whose numbers come up after a rest.
  var _rises = false;

  /// Whether no workout was ever finished, so that the first rest says what it is.
  var _firstEver = false;

  /// Whether the alert question has had its turn on this page.
  var _asked = false;

  /// The set whose hold was ended early, and the time it had planned, which "Undo" puts back.
  (int, int)? _cut;

  /// The set whose first side was ended early, while the sides are changed.
  int? _changing;

  int? _shown;

  @override
  void initState() {
    super.initState();
    _model.addListener(_report);
    if (settings.value.keepAwake) {
      _awake = true;
      _keepAwake(true);
    }
    _report();
    _app;
    store.workouts(limit: 1).then((done) {
      if (mounted && done.isEmpty) setState(() => _firstEver = true);
    }).ignore();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tellWatching();
  }

  /// In front means: nothing over this page, and the app what one sees.
  void _tellWatching() {
    final app = WidgetsBinding.instance.lifecycleState;
    _model.watch((ModalRoute.isCurrentOf(context) ?? false) && (app == null || app == AppLifecycleState.resumed));
  }

  @override
  void dispose() {
    _model.removeListener(_report);
    _app.dispose();
    _model.watch(false);
    _unblock?.cancel();
    if (_awake) _keepAwake(false);
    super.dispose();
  }

  Future<void> _askOnce() async {
    if (_model.workout == null || !await _model.shouldAskAlerts() || !mounted) return;
    await askAboutAlerts(context);
  }

  Future<void> _keepAwake(bool on) async {
    try {
      await _model.keepScreenOn(on);
    } catch (e) {
      _model.error = 'The screen may turn off: ${errorText(e)}';
      _report();
    }
  }

  void _report() {
    if (_model.error == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) showLiveError(context);
    });
  }

  /// Notes a new rest, and the end of one that was watched.
  void _watchRest(Workout workout) {
    final rest = workout.rest;
    final running = _model.restLeft != null;
    if (rest?.afterSet != _restSet) {
      _restSet = rest?.afterSet;
      _small = false;
    }
    final ran = _resting;
    _resting = running ? rest!.afterSet : null;
    // Asked when there is first something to tell: a rest that runs.
    if (running && !_asked) {
      _asked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _askOnce());
    }
    if (!running && ran != null && ran == rest?.afterSet) {
      _small = false;
      _rises = true;
      _block();
      WidgetsBinding.instance.addPostFrameCallback((_) => _sayRestOver());
    }
  }

  /// Ignores taps for a moment: once a rest is over, so a finger on its way to "+30 s" does not do
  /// the set, and once "Together" closes, so its "Back" tapped twice presses nothing here.
  void _block() {
    _blocked = true;
    _unblock?.cancel();
    _unblock = Timer(settleTime, () {
      if (mounted) setState(() => _blocked = false);
    });
  }

  void _sayRestOver() {
    final current = _model.current;
    if (!mounted || current == null) return;
    final (row, at) = current;
    final said = [
      'Rest is over. ${row.exercise.name}',
      setName(row.sets, at).toLowerCase(),
      setLine(row.exercise, row.sets[at].values, spoken: true),
    ].where((part) => part.isNotEmpty).join(', ');
    SemanticsService.sendAnnouncement(View.of(context), '$said.', TextDirection.ltr);
  }

  /// Something was tapped: "Rest is over" has been seen, and "Undo" had its chance.
  void _acted() {
    // Not a tap that was ignored because the rest had only just ended.
    if (_blocked) return;
    if (_model.workout?.rest != null && _model.restLeft == null) _model.skipRest();
    _model.touched();
  }

  /// Fetches the 3D of the exercise in hand ahead of "How to".
  void _look(WorkoutExercise row) {
    final exercise = row.exercise;
    if (row.id != _shown) {
      _shown = row.id;
      if (hasClip(exercise.clipId)) clips.ensure(exercise.clipId!, female: settings.value.femaleBody).ignore();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: LiveBuilder(
      builder: (context) {
        final workout = _model.workout;
        if (workout == null) return const SizedBox();
        _watchRest(workout);
        final (key, page) = _page(workout);
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          excludeFromSemantics: true,
          onTap: _acted,
          child: IgnorePointer(
            ignoring: _blocked,
            // What just took the place of another is not pressed by a second tap.
            child: Settle(key: ValueKey(key), child: page),
          ),
        );
      },
    ),
  );

  (Object, Widget) _page(Workout workout) {
    final exercises = workout.exercises;
    final hold = workout.hold;
    if (hold != null) {
      for (final row in exercises) {
        final at = row.sets.indexWhere((s) => s.id == hold.setId);
        if (at < 0) continue;
        final over = _model.holdLeft == Duration.zero;
        return (
          ('clock', hold.setId, hold.secondSide, over),
          ClockPage(
            this,
            row: row,
            at: at,
            secondSide: hold.secondSide,
            left: _model.holdLeft!,
            fullS: hold.fullS.toInt(),
          ),
        );
      }
    }
    if (_model.current case (final row, final at) when row.sets[at].id == _changing && row.sets[at].doneAtMs == null) {
      final full = row.sets[at].values.durationS!.toInt();
      return (
        ('clock', _changing, false, true),
        ClockPage(this, row: row, at: at, secondSide: false, left: Duration.zero, fullS: full),
      );
    }
    final rest = workout.rest;
    final left = _model.restLeft;
    if (rest != null && left != null && !_small) {
      final sets = exercises.expand((e) => e.sets).where((s) => s.doneAtMs != null).length;
      return (('rest', rest.afterSet), RestPage(this, rest: rest, left: left, first: _firstEver && sets == 1));
    }
    if (exercises.isEmpty) return ('empty', EmptyPage(this));
    final opened = exercises.where((e) => e.id == _model.openedExercise).firstOrNull;
    final current = _model.current;
    // Nothing of a skipped part is left to do, nor of a warm-up once the training has begun.
    final trained = exercises.any((e) => e.section != Section.warmUp && e.sets.any((s) => s.doneAtMs != null));
    final any = exercises.any((e) => e.sets.any((s) => s.doneAtMs != null));
    final allDone =
        exercises.every(
          (e) => e.skipped || (trained && e.section == Section.warmUp) || e.sets.every((s) => s.doneAtMs != null),
        ) &&
        (any || exercises.every((e) => e.skipped));
    final editing = current != null && _model.editing == workout.currentSet;
    final undo = _model.undoable != null;
    final row = opened ?? current?.$1;
    // A warm-up one went back to is shown, though all else is done.
    final chosen = current != null && !current.$1.skipped && current.$1.sets[current.$2].doneAtMs == null;
    if (opened == null && !editing && (row == null || allDone && !chosen)) {
      return ('done', AllDonePage(this, last: row ?? exercises.last, undo: undo));
    }
    row!;
    final at = row.id == current?.$1.id
        ? current!.$2
        : row.sets.isEmpty
        ? -1
        : row.sets.indexWhere((s) => s.doneAtMs == null).clamp(0, row.sets.length - 1);
    _look(row);
    final set = at < 0 ? null : row.sets[at];
    Widget page = SetPage(
      this,
      row: row,
      at: at,
      editing: editing,
      undo: undo,
      restLine: rest == null ? null : RestLine(left: left, onTap: left == null ? moreRest : showRest),
    );
    if (_rises) page = Rise(key: ValueKey(set?.id), duration: motion(context, 200), child: page);
    return (('set', row.id, set?.id, editing, set?.values.weightGrams == null), page);
  }

  @override
  void back() => Navigator.maybePop(context);

  @override
  void undo() {
    final set = _model.undoable ?? _model.workout?.rest?.afterSet;
    if (set == null) return;
    _model.undo(set);
    if (_cut case (final cut, final planned) when cut == set) {
      _cut = null;
      _setDuration(cut, planned);
    }
  }

  void _setDuration(int set, int seconds) => _model.setValues(
    set,
    (v) => Values(weightGrams: v.weightGrams, reps: v.reps, durationS: seconds, distanceM: v.distanceM),
  );

  @override
  Future<void> enough(WorkoutExercise row, int at) async {
    _acted();
    final hold = _model.workout?.hold, left = _model.holdLeft;
    if (hold == null || left == null) return;
    final id = hold.setId.toInt();
    final passed = hold.fullS.toInt() - (left.inMilliseconds / 1000).ceil();
    if (_cut?.$1 != id) _cut = (id, row.sets[at].values.durationS!.toInt());
    // One time is kept for both sides: the other is held as long, so the shorter of the two is kept.
    final change = isOneSided(row.exercise.id) && !hold.secondSide;
    if (change) _changing = id;
    _setDuration(id, passed);
    if (change) {
      await _model.stopHold();
    } else {
      await doneAlready(row, at);
    }
  }

  @override
  void notDone(int setId) => _model.undo(setId);

  @override
  Future<void> list() async {
    _acted();
    final chosen = await showWorkout(context);
    if (chosen == null || !mounted) return;
    if (chosen.add) return addExercises();
    if (chosen.finish) return finish();
    final row = chosen.go;
    if (row == null) return;
    if (row.skipped) await _model.skipExercise(row.id, skipped: false);
    final now = _model.workout?.exercises.where((e) => e.id == row.id).firstOrNull;
    if (now != null) await goTo(now);
  }

  @override
  Future<void> together() async {
    _acted();
    final page = inRoomOf(context, const TogetherPage());
    final set = await Navigator.push(context, MaterialPageRoute<int>(builder: (_) => page));
    if (!mounted) return;
    if (set == null) return setState(_block);
    final current = _model.current;
    if (current == null) return;
    final (row, at) = current;
    // Only the set the button named, and only while it is still to do.
    if (row.sets[at].id == set && row.sets[at].doneAtMs == null) await done(row, at);
  }

  @override
  Future<void> goTo(WorkoutExercise row) async {
    _acted();
    setState(() => _small = true);
    // One without a set is shown, so that it can get one.
    await _model.open(row);
  }

  @override
  void showRest() => setState(() => _small = false);

  @override
  Future<void> sets(WorkoutExercise row) async {
    _acted();
    await showSets(context, row);
  }

  @override
  Future<void> howTo(WorkoutExercise row) async {
    _acted();
    await showHowTo(context, row.exercise);
  }

  @override
  Future<void> swap(WorkoutExercise row) async {
    _acted();
    await showSwapSheet(context, row);
  }

  @override
  void skipPart(Section section) {
    _acted();
    _model.skipPart(section, skipped: true);
  }

  @override
  Future<void> done(WorkoutExercise row, int at) async {
    _acted();
    final set = row.sets[at];
    if (set.doneAtMs != null) {
      await _model.stopEditing();
      // Back to the rest, if one runs.
      if (mounted) showRest();
      return;
    }
    if (isTimed(row.exercise, set.values)) {
      await _model.startHold(set.id);
      return;
    }
    // A step just pressed may not have reached this page yet. Zero is a weight.
    if (row.section == Section.workout &&
        needsWeight(row.exercise) &&
        set.values.weightGrams == null &&
        (await _model.settledSet(set.id))?.values.weightGrams == null) {
      if (mounted) await chooseWeight(row, at);
      return;
    }
    // A new exercise has none yet: ask, rather than only complain.
    if (fieldsFor(row.exercise).contains(Field.reps) &&
        set.values.reps == null &&
        (await _model.settledSet(set.id))?.values.reps == null) {
      if (mounted) type(row, at, Field.reps);
      return;
    }
    await doneAlready(row, at);
  }

  @override
  Future<void> doneAlready(WorkoutExercise row, int at) async {
    _acted();
    _rises = false;
    if (!await _model.complete(row.sets[at].id)) return;
    unawaited(HapticFeedback.mediumImpact());
    _sayDone();
  }

  /// "Done", and the rest that starts, said as one.
  void _sayDone() {
    if (!mounted) return;
    final rest = _model.workout?.rest;
    final said = rest == null ? 'Done.' : 'Done. Rest, ${spokenTime(Duration(seconds: rest.fullS))}.';
    SemanticsService.sendAnnouncement(View.of(context), said, TextDirection.ltr);
  }

  @override
  void type(WorkoutExercise row, int at, Field field) {
    _model.touched();
    editNumber(context, row, at, field);
  }

  @override
  void step(WorkoutExercise row, int at, Field field, int by) {
    final amount = Amount(row.exercise, field);
    final set = row.sets[at].id;
    _model.setValues(set, (v) => amount.put(v, amount.step(amount.of(v), by)));
  }

  @override
  Future<void> chooseWeight(WorkoutExercise row, int at) async {
    _acted();
    final barbell = row.exercise.equipment.contains('Barbell');
    final bar = settings.value.pounds ? '45 lb' : '20 kg';
    final about = Text.rich(
      TextSpan(
        children: [
          TextSpan(text: 'Choose a light weight.', style: AppType.weight(600, 16)),
          // A warm-up is light on purpose; how near the limit says nothing about it.
          TextSpan(
            text: row.sets[at].setType == SetType.warmUp
                ? ' About half of what you will lift.'
                : ' Stop while you could still do 2 more.',
          ),
          if (barbell) TextSpan(text: ' The empty bar usually weighs $bar.'),
        ],
      ),
      style: AppType.text.copyWith(fontSize: 18),
    );
    final grams = await openSheet<int>(
      context,
      (_) => NumberPad(Amount(row.exercise, Field.weight), null, about: about),
    );
    if (grams != null) await _model.chooseWeight(row.id, row.sets[at].setType, grams);
  }

  @override
  void addSet(WorkoutExercise row) => _model.addSet(row.id);

  @override
  Future<void> finish() => finishWorkout(context);

  @override
  Future<void> finishDone({required bool updatePlan}) => finishWorkout(context, updatePlan: updatePlan);

  /// Nothing is lost, so there is nothing to ask.
  @override
  Future<void> discard() async {
    final navigator = Navigator.of(context);
    if (await _model.discard() && mounted) navigator.pop();
  }

  @override
  Future<void> addExercises() async {
    _acted();
    final ids = await pickExercises(context);
    if (ids.isNotEmpty) await _model.addExercises(ids);
  }

  @override
  void moreRest() => _model.changeRest(30);

  @override
  void goNow() {
    _rises = true;
    _model.skipRest();
  }

  @override
  void stopHold() {
    _changing = null;
    _model.stopHold();
  }

  @override
  void startHold(int setId, {bool secondSide = false}) {
    _changing = null;
    _model.startHold(setId, secondSide: secondSide);
  }
}
