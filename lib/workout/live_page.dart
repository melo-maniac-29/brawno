import 'dart:async';

import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_picker.dart';
import 'package:fit_app/library/model_view.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/team/strip.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/finish_page.dart';
import 'package:fit_app/workout/live_exercises.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/open_workout.dart';
import 'package:fit_app/workout/rest_dock.dart';
import 'package:fit_app/workout/sections.dart';
import 'package:fit_app/workout/set_dock.dart';
import 'package:flutter/rendering.dart';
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
  int? _shownSet;
  Size? _size;
  final _currentKey = GlobalKey();
  final _demoKey = GlobalKey();

  /// The one exercise showing how to do it, as its row and movement: a swap closes it.
  (int, String)? _demo;
  String? _mistake;
  final _scroll = ScrollController();
  final _ticks = <_Tick>{};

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
  void didChangeDependencies() {
    super.didChangeDependencies();
    final cover = ModalRoute.of(context)?.secondaryAnimation;
    if (cover == _cover) return;
    _cover?.removeStatusListener(_covered);
    _cover = cover?..addStatusListener(_covered);
  }

  @override
  void dispose() {
    _model.removeListener(_report);
    _scroll.dispose();
    for (final tick in _ticks) {
      tick.settle?.cancel();
    }
    if (_awake) _keepAwake(false);
    _cover?.removeStatusListener(_covered);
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

  /// Brings the current exercise into view when the page opens or resizes and when
  /// the workout moves on to another one. Within one exercise only the current set.
  void _follow(WorkoutExercise? shown) {
    final exerciseId = shown?.id;
    final id = _model.workout!.currentSet;
    final size = MediaQuery.sizeOf(context);
    if (exerciseId == _shownExercise && id == _shownSet && size == _size) return;
    final changed = exerciseId != _shownExercise;
    final whole = changed || size != _size;
    _size = size;
    _shownExercise = exerciseId;
    _shownSet = id;
    if (exerciseId == null) return;
    // Preload only the current demo, as before.
    final clip = shown!.exercise.clipId;
    if (changed && hasClip(clip)) clips.ensure(clip!, female: settings.value.femaleBody).ignore();
    if (id == null || !shown.sets.any((s) => s.id == id)) return;
    // On resume the current table can be many screens down the lazy list.
    var searching = false;
    void reveal(Duration _) {
      if (!mounted || !_scroll.hasClients || id != _shownSet) return;
      final target = _currentKey.currentContext;
      if (target == null) {
        final position = _scroll.position;
        if (!searching && position.extentBefore > 0) {
          _scroll.jumpTo(0);
        } else {
          if (position.extentAfter == 0 || position.viewportDimension == 0) return;
          _scroll.jumpTo(position.pixels + position.viewportDimension.clamp(0, position.extentAfter));
        }
        searching = true;
        WidgetsBinding.instance.addPostFrameCallback(reveal);
        return;
      }
      if (whole) {
        if (!_showWhole(target)) _showAround(target);
        return;
      }
      Scrollable.ensureVisible(target, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
      Scrollable.ensureVisible(target, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart);
    }

    WidgetsBinding.instance.addPostFrameCallback(reveal);
  }

  /// Brings all of the exercise around [row] into view, if the list is tall enough for it.
  bool _showWhole(BuildContext row) {
    late Element exercise;
    row.visitAncestorElements((above) {
      exercise = above;
      return above.widget is! LiveExercise;
    });
    final box = exercise.findRenderObject()! as RenderBox;
    final position = _scroll.position;
    if (box.size.height > position.viewportDimension) return false;
    final viewport = RenderAbstractViewport.of(box);
    final top = viewport.getOffsetToReveal(box, 0).offset, bottom = viewport.getOffsetToReveal(box, 1).offset;
    if (position.pixels > top || position.pixels < bottom) Scrollable.ensureVisible(exercise);
    return true;
  }

  /// For an exercise too tall for the screen: [row] goes to the middle, so what comes
  /// next shows, unless it can be seen with room around it already.
  void _showAround(BuildContext row) {
    final box = row.findRenderObject()! as RenderBox;
    final viewport = RenderAbstractViewport.of(box);
    final top = viewport.getOffsetToReveal(box, 0).offset, bottom = viewport.getOffsetToReveal(box, 1).offset;
    final room = box.size.height, at = _scroll.position.pixels;
    if (at >= bottom + room && at <= top - room) return;
    Scrollable.ensureVisible(row, alignment: 0.5);
  }

  /// Whether a set was just ticked about [at]. The list may have moved something
  /// else under the finger since, which a second tap does not mean to press.
  bool _justTicked(Offset at) => _ticks.any((tick) => tick.at != null && (at - tick.at!).distance < 40);

  /// Opens how to do [row], closing any other, or closes it. [picture] stays
  /// where it is on the screen, then the page moves only if the demo is cut off.
  void _showDemo(WorkoutExercise row, BuildContext picture) {
    final wanted = (row.id, row.exercise.id);
    double top() => (picture.findRenderObject()! as RenderBox).localToGlobal(Offset.zero).dy;
    final was = top();
    setState(() {
      _demo = _demo == wanted ? null : wanted;
      _mistake = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !picture.mounted || !_scroll.hasClients) return;
      // One that closed further up has pulled the page along.
      final moved = top() - was;
      if (moved.abs() > 0.5) {
        _scroll.jumpTo((_scroll.offset + moved).clamp(0, _scroll.position.maxScrollExtent));
      }
      final demo = _demoKey.currentContext;
      if (demo == null) return;
      // The top wins when it cannot all be seen.
      Scrollable.ensureVisible(demo, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
      Scrollable.ensureVisible(demo, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart);
    });
  }

  void _closeDemo() => setState(() => _demo = null);

  /// Runs while another page is laid over this one. Sheets do not move it.
  Animation<double>? _cover;

  void _covered(AnimationStatus status) {
    // Its 3D view is costly, and the page above may have one of its own.
    if (status == AnimationStatus.forward && _demo != null) _closeDemo();
  }

  /// [at] is where the finger was, or null for a screen reader or a keyboard.
  Future<void> _toggle(WorkoutExercise row, int index, Offset? at) async {
    final set = row.sets[index];
    // The second tap of a double tap: the same tick would now do the opposite, even if its row
    // moved. A finger is already stopped by [_justTicked]; a key or a screen reader is not.
    if (_ticks.any((tick) => tick.set == set.id)) return;
    final tick = _Tick(set.id, at);
    _ticks.add(tick);
    final changed = set.doneAtMs == null ? await completeSet(context, row, index) : await _model.undo(set.id);
    if (changed && mounted) {
      tick.settle = Timer(Settle.time, () => _ticks.remove(tick));
    } else {
      _ticks.remove(tick);
    }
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

  /// Nothing is lost, so there is nothing to ask.
  Future<void> _discardEmpty() async {
    final navigator = Navigator.of(context);
    if (await _model.discard() && mounted) navigator.pop();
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
          if (workout.exercises.isEmpty) return _empty(context, workout);
          final current = _model.current;
          final shown =
              workout.exercises.where((e) => e.id == _model.openedExercise).firstOrNull ??
              current?.$1 ??
              workout.exercises.firstOrNull;
          _follow(shown);
          return LayoutBuilder(
            builder: (context, size) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Header(workout, _model.elapsed, SlantButton('Finish', _finish)),
                TeamStrip(),
                Expanded(
                  child: _TapGuard(
                    blocks: _justTicked,
                    child: ListView.builder(
                      controller: _scroll,
                      itemCount: workout.exercises.length + 1,
                      itemBuilder: (context, i) {
                        if (i == workout.exercises.length) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                            child: SlantButton('Add exercise', _addExercises, icon: Icons.add, wide: true),
                          );
                        }
                        final e = workout.exercises[i];
                        final open = _demo == (e.id, e.exercise.id);
                        final starts = i == 0 || workout.exercises[i - 1].section != e.section;
                        final head = starts && workout.exercises.any((x) => x.section != Section.workout)
                            ? _head(workout, e.section)
                            : null;
                        // What is left out shows only its heading; what was done of it stays in sight.
                        final row = e.skipped && !e.sets.any((s) => s.doneAtMs != null)
                            ? null
                            : LiveExercise(
                                e,
                                currentKey: e.id == shown?.id ? _currentKey : null,
                                toggle: _toggle,
                                open: open,
                                mistake: open ? _mistake : null,
                                demoKey: open ? _demoKey : null,
                                onDemo: (picture) => _showDemo(e, picture),
                                onMistake: (mistake) => setState(() => _mistake = mistake),
                                onLeave: _closeDemo,
                              );
                        if (head == null) return row ?? const SizedBox.shrink();
                        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [head, ?row]);
                      },
                    ),
                  ),
                ),
                // With very large text the dock may scroll rather than push the page off the screen.
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: size.maxHeight * 0.5),
                  child: SingleChildScrollView(reverse: true, child: _dock(current)),
                ),
              ],
            ),
          );
        },
      ),
    ),
  );

  /// The name of a part, and for the warm-up and the stretch one tap to leave it out or take it back.
  Widget _head(Workout workout, Section section) {
    final rows = workout.exercises.where((e) => e.section == section);
    final out = rows.any((e) => e.skipped);
    final left = rows.any((e) => !e.skipped && e.sets.any((s) => s.doneAtMs == null));
    return SectionHead(
      // What was done before skipping stays in sight.
      !out
          ? sectionName(section)
          : '${sectionName(section)}, ${rows.every((e) => e.skipped) ? 'skipped' : 'partly skipped'}',
      action: section == Section.workout
          ? null
          : out
          ? TextAction('Bring back', () => _model.skipPart(section, skipped: false), end: true)
          : left
          ? TextAction(
              section == Section.warmUp ? 'Skip warm-up' : 'Skip stretching',
              () => _model.skipPart(section, skipped: true),
              end: true,
            )
          : null,
    );
  }

  /// A workout with nothing in it yet.
  Widget _empty(BuildContext context, Workout workout) {
    final text = Theme.of(context).textTheme;
    // The button that started it was about here; a double tap must not press one of these.
    return Settle(
      key: const ValueKey('nothing yet'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Header(workout, _model.elapsed, SlantButton('Discard', _discardEmpty)),
          TeamStrip(),
          Expanded(
            child: FillScroll(
              end: true,
              children: [
                const ExerciseLine(['dumbbell-bench-press', 'barbell-squat', 'dumbbell-curl'], height: 188),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text('What are you doing first?', style: text.headlineLarge!.copyWith(fontSize: 32)),
                      ),
                      const SizedBox(height: 8),
                      Text('Next time, your weights will be waiting.', style: TextStyle(color: context.colors.dim)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(padding: const EdgeInsets.fromLTRB(24, 8, 24, 16), child: MainButton('Add exercises', _addExercises)),
        ],
      ),
    );
  }

  Widget _dock((WorkoutExercise, int)? current) {
    final workout = _model.workout!;
    final rest = workout.rest;
    final left = _model.restLeft;
    // Nothing of a skipped part is left to do, nor of a warm-up once the training has begun.
    final trained = workout.exercises.any((e) => e.section != Section.warmUp && e.sets.any((s) => s.doneAtMs != null));
    final allDone =
        workout.exercises.any((e) => e.sets.any((s) => s.doneAtMs != null)) &&
        workout.exercises.every(
          (e) => e.skipped || (trained && e.section == Section.warmUp) || e.sets.every((s) => s.doneAtMs != null),
        );

    final (Object key, Widget dock) = switch (current) {
      _ when rest != null && left != null => (
        'rest',
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [if (_model.askAlerts) const _AlertQuestion(), RestDock(rest, left)],
        ),
      ),
      _ when allDone && (current == null || _model.editing != workout.currentSet) => (
        'finish',
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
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
      _ => ('empty', const SizedBox.shrink()),
    };
    return Settle(key: ValueKey(key), child: dock);
  }
}

/// Swallows a finger where [blocks] says so. A screen reader acts on the
/// controls themselves, so nothing is in its way.
class _TapGuard extends SingleChildRenderObjectWidget {
  const _TapGuard({required this.blocks, required super.child});
  final bool Function(Offset global) blocks;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderTapGuard(blocks);

  @override
  void updateRenderObject(BuildContext context, _RenderTapGuard renderObject) => renderObject.blocks = blocks;
}

class _RenderTapGuard extends RenderProxyBox {
  _RenderTapGuard(this.blocks);
  bool Function(Offset global) blocks;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!size.contains(position) || !blocks(localToGlobal(position))) {
      return super.hitTest(result, position: position);
    }
    result.add(BoxHitTestEntry(this, position));
    return true;
  }
}

/// A tap on a tick that is still fresh.
class _Tick {
  _Tick(this.set, this.at);
  final int set;
  final Offset? at;
  Timer? settle;
}

/// Why the app would like to post notifications, above the rest it is about.
class _AlertQuestion extends StatelessWidget {
  const _AlertQuestion();

  @override
  Widget build(BuildContext context) => Container(
    color: context.colors.up,
    // The rest below brings its own space.
    padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Hear when rest is over, also with the app closed?', style: Theme.of(context).textTheme.titleSmall),
        Wrap(
          spacing: 24,
          children: [
            TextAction('Alert me', () => live.setAlerts(true)),
            TextAction('No thanks', () => live.setAlerts(false)),
          ],
        ),
      ],
    ),
  );
}

class _Header extends StatelessWidget {
  const _Header(this.workout, this.elapsed, this.action);
  final Workout workout;
  final Duration elapsed;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    // Sets are what is trained; a warm-up and a stretch are not counted among them.
    final work = workout.exercises.where((e) => e.section == Section.workout);
    final sets = (work.isEmpty ? workout.exercises : work).expand((e) => e.sets);
    final current = live.current?.$1.section == Section.workout ? live.current : null;
    final small = text.bodySmall!.copyWith(color: context.colors.dim);
    final minimize = IconButton(
      tooltip: 'Minimize workout',
      color: context.colors.ink,
      onPressed: () => Navigator.maybePop(context),
      icon: const Icon(Icons.keyboard_arrow_down),
    );
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          workout.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: text.headlineSmall!.copyWith(fontSize: 24, height: 1.05),
        ),
        const SizedBox(height: 2),
        Wrap(
          spacing: 12,
          children: [
            Text(
              '${formatClock(elapsed)}, ${sets.where((s) => s.doneAtMs != null).length} of ${sets.length} sets',
              style: small,
            ),
            if (current != null && !isBigText(context))
              Text('Set ${current.$2 + 1} of ${current.$1.sets.length}', style: small),
          ],
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      // Large words get the whole width, under the buttons.
      child: isBigText(context)
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [minimize, action]),
                Padding(padding: const EdgeInsets.only(left: 16), child: title),
              ],
            )
          : Row(
              children: [
                minimize,
                Expanded(child: title),
                const SizedBox(width: 8),
                action,
              ],
            ),
    );
  }
}
