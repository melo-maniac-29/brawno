import 'dart:async';

import 'package:fit_app/app.dart';
import 'package:fit_app/progress/records.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/team/session.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/workout/done_page.dart';
import 'package:fit_app/workout/finish_sheet.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/live_page.dart';
import 'package:material_ui/material_ui.dart';

/// The name of the live workout's page.
const liveRoute = 'live';

/// Opens the live workout. Starts one first if none is running: from [routineId], as [again] the
/// finished workout with that id, or empty. With [lighter] there is less to lift. [onRunning] is called once it runs, before its page opens.
Future<void> openWorkout(
  BuildContext context, {
  int? routineId,
  int? again,
  bool lighter = false,
  bool shorter = false,
  Future<void> Function()? onRunning,
}) async {
  final model = live;
  if (model.pageOpen) return;
  model.pageOpen = true;
  try {
    final wasRunning = model.workout != null;
    Future<bool> start() => again != null
        ? model.startAgain(again)
        : shorter
        ? model.startShorter(routineId!, lighter: lighter)
        : lighter
        ? model.startLighter(routineId!)
        : model.start(routineId);
    if (!wasRunning && !await start()) {
      // It may be running already without this app knowing.
      await model.load();
      if (model.workout == null) {
        if (context.mounted) showLiveError(context);
        return;
      }
    }
    if (!context.mounted) return;
    if (wasRunning && (routineId != null || again != null)) {
      model.error = 'A workout is already running. Finish it first.';
    }
    // Held now, as [onRunning] may take the page of [context] away.
    final navigator = Navigator.of(context);
    await onRunning?.call();
    if (!navigator.mounted) return;
    // The workout slides up over the page it was started from.
    final time = motion(navigator.context, 280);
    await navigator.push(
      PageRouteBuilder<void>(
        settings: const RouteSettings(name: liveRoute),
        transitionDuration: time,
        reverseTransitionDuration: time,
        pageBuilder: (_, _, _) => const LivePage(),
        transitionsBuilder: (_, animation, _, page) => SlideTransition(
          position: Tween(
            begin: const Offset(0, 1),
            end: Offset.zero,
          ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOut)),
          child: page,
        ),
      ),
    );
  } finally {
    model.pageOpen = false;
  }
}

/// "yesterday at 18:42", when the workout ends with its last set and not now.
String? endedEarlier(LiveModel model) {
  if (model.recent) return null;
  final end = model.endsAtMs;
  return '${relativeDay(dayOf(end), dayOf(model.now()), inText: true)} at ${timeOfDayText(end)}';
}

/// Saves the running workout and shows what was done. When there is something to say or to choose
/// it asks first, and it can then be thrown away. With [updatePlan] all has been said and chosen
/// already, and it saves at once.
Future<void> finishWorkout(BuildContext context, {bool? updatePlan}) async {
  final model = live;
  if (model.finishOpen) return;
  model.finishOpen = true;
  try {
    await _finish(context, model, updatePlan);
  } finally {
    model.finishOpen = false;
  }
}

Future<void> _finish(BuildContext context, LiveModel model, bool? chosen) async {
  final check = await model.finishCheck();
  final workout = model.workout;
  if (!context.mounted) return;
  if (check == null || workout == null) return showLiveError(context);
  // Held now, as the page of [context] goes with the workout.
  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final end = model.endsAtMs;
  final earlier = endedEarlier(model);

  var updatePlan = chosen ?? false;
  if (chosen == null && (check.done == 0 || check.undone > 0 || check.routineChanged || earlier != null)) {
    final work = [
      for (final e in workout.exercises)
        if (e.section == Section.workout) ...e.sets,
    ];
    final ending = await openSheet<Ending>(
      context,
      (_) => check.done == 0
          ? const FinishSheet.nothing()
          : FinishSheet(
              done: work.where((s) => s.doneAtMs != null).length,
              sets: work.length,
              changed: check.routineChanged,
              lastSet: earlier,
            ),
    );
    if (ending == null || !navigator.mounted) return;
    if (ending.delete) return _delete(navigator, messenger, model, ask: check.done > 0);
    updatePlan = ending.updatePlan;
  }

  // Read before saving, as afterwards this workout holds the bests.
  final here = navigator.context;
  if (!here.mounted) return;
  final before = <String, List<ExerciseRecord>>{};
  if (!await attempt(here, () async {
    for (final one in newRecords(workout)) {
      before[one.exercise.id] = await store.exerciseRecords(id: one.exercise.id);
    }
  })) {
    return;
  }
  final saved = await model.finish(name: workout.name, notes: workout.notes, endedMs: end, updateRoutine: updatePlan);
  if (!navigator.mounted) return;
  if (!saved) return showLiveError(navigator.context);
  navigator.popUntil((route) => route.isFirst);
  unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => DonePage(workout.id, before: before))));
}

Future<void> _delete(
  NavigatorState navigator,
  ScaffoldMessengerState messenger,
  LiveModel model, {
  required bool ask,
}) async {
  if (ask) {
    final sure = await confirm(
      navigator.context,
      title: 'Delete this workout?',
      body: 'All of it is gone for good.',
      action: 'Delete',
      cancel: 'Keep it',
    );
    if (!sure) return;
  }
  final cut = (team?.attached ?? false) && !team!.connected;
  if (!await model.discard() || !navigator.mounted) return;
  navigator.popUntil((route) => route.isFirst);
  if (cut) showNote(messenger, othersLater);
}

/// Says what the running workout reported, once.
void showLiveError(BuildContext context) {
  final message = live.error;
  if (message == null) return;
  live.error = null;
  showError(context, message);
}

/// Rebuilds with the running workout, the settings and, twice a second, the clock: while a rest or a
/// hold counts down, or always with [elapsed]. Drawing when nothing moves, or under another page,
/// costs battery and disturbs screen readers.
class LiveBuilder extends StatefulWidget {
  const LiveBuilder({super.key, this.elapsed = false, required this.builder});

  /// Whether the time since the start is shown.
  final bool elapsed;
  final WidgetBuilder builder;

  @override
  State<LiveBuilder> createState() => _LiveBuilderState();
}

class _LiveBuilderState extends State<LiveBuilder> {
  Timer? _clock;
  var _seen = true;
  var _counting = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _seen = TickerMode.valuesOf(context).enabled;
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  void _tick() {
    final counted = _counting;
    _counting = live.restLeft != null || (live.holdLeft ?? Duration.zero) > Duration.zero;
    // Once more as it runs out.
    _seen && (widget.elapsed || _counting || counted) ? setState(() {}) : live.ring();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([live, settings]),
    builder: (context, _) {
      // Whatever draws the clock tells when it runs out.
      live.ring();
      if (live.workout == null) {
        _clock?.cancel();
        _clock = null;
      } else {
        _clock ??= Timer.periodic(const Duration(milliseconds: 500), (_) => _tick());
      }
      return widget.builder(context);
    },
  );
}
