import 'dart:async';

import 'package:fit_app/workout/finish_page.dart';
import 'package:fit_app/app.dart';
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
  Future<void> Function()? onRunning,
}) async {
  final model = live;
  if (model.pageOpen) return;
  model.pageOpen = true;
  try {
    final wasRunning = model.workout != null;
    Future<bool> start() => again != null
        ? model.startAgain(again)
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

/// Opens the page on which the running workout is saved or thrown away.
Future<void> finishWorkout(BuildContext context) async {
  final model = live;
  if (model.finishOpen) return;
  model.finishOpen = true;
  try {
    final check = await model.finishCheck();
    if (check != null && context.mounted) {
      // Left a while ago, it ended with its last set, not now.
      final ended = model.recent ? model.now() : model.lastActiveMs;
      await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => FinishPage(check, ended)));
    }
  } finally {
    model.finishOpen = false;
  }
}

/// Says what the running workout reported, once.
void showLiveError(BuildContext context) {
  final message = live.error;
  if (message == null) return;
  live.error = null;
  showError(context, message);
}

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
      // Whatever draws the clock tells when it runs out.
      live.ring();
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
