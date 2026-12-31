/// The ways into training together: from Today, a routine or a plan, and what starting or joining needs.
library;

import 'dart:async';

import 'package:fit_app/team/join_page.dart';
import 'package:fit_app/meet/make_page.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/edit_profile_page.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/sign_in.dart';
import 'package:fit_app/team/session.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/open_workout.dart';
import 'package:material_ui/material_ui.dart';

/// Why signing in is asked for here.
const _whySignIn = 'Team workouts need an account, so that only people you let in see your sets.';

/// Settled before anyone sees anything, and changed any time in the team workout.
class HideWeightsRow extends StatelessWidget {
  const HideWeightsRow({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: team!,
    builder: (context, _) => SwitchRow(
      'Hide my weights',
      under: 'Others see how many times you did each set, not your weights.',
      value: team!.hideWeights,
      onChanged: (on) => team!.hideWeights = on,
    ),
  );
}

/// The routine a team workout may start from: its name, and where it is, saved if need be.
typedef Startable = ({String name, Future<int> Function() save});

/// The way in, from Today, a routine or a one-day plan. Nothing in a build without the online part.
class TeamEntry extends StatelessWidget {
  const TeamEntry({
    super.key,
    this.routine,
    this.padding = const EdgeInsets.fromLTRB(24, 8, 24, 0),
    this.quiet = false,
    this.label = 'Train together',
  });

  /// What leads in, before one is in a team workout.
  final String label;

  /// Written as words, on a page that has one button only.
  final bool quiet;
  final Startable? routine;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final session = team;
    if (session == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: Listenable.merge([session, live]),
      builder: (context, _) {
        final label = session.attached ? 'Your team workout' : this.label;
        void open() => session.attached
            ? openWorkout(context)
            // From today's workout it is "now"; elsewhere the day is chosen.
            : openMake(context, routine: routine, now: routine != null);
        if (quiet) return QuietAction(label, open);
        return Padding(
          padding: padding,
          child: PillButton(label, open, wide: true, icon: Icons.group_outlined),
        );
      },
    );
  }
}

/// Opens the running workout over the tabs.
void showTeamWorkout(NavigatorState navigator) {
  navigator.popUntil((route) => route.isFirst || route.settings.name == liveRoute);
  if (!live.pageOpen) unawaited(openWorkout(navigator.context));
}

/// Said wherever someone under 18 tries.
const adultsOnly = 'Team workouts are for people 18 and over. You can still share a plan and train side by side.';

/// True when the account may train with others: adult and with a name, asking for either if need be.
Future<bool> readyForTeam(BuildContext context) async {
  if (!await ensureSignedIn(context, _whySignIn) || !context.mounted) return false;
  if (!online!.adult) {
    if (context.mounted) showNote(ScaffoldMessenger.of(context), adultsOnly);
    return false;
  }
  var me = await online!.ask((api) => api.me());
  if (me.profile.name.isNotEmpty) return true;
  if (!context.mounted) return false;
  final saved = await Navigator.push<bool>(
    context,
    MaterialPageRoute(
      builder: (_) =>
          EditProfilePage(me.profile, why: 'Add your name first, so others know who they are training with.'),
    ),
  );
  if (saved != true) return false;
  me = await online!.ask((api) => api.me());
  return me.profile.name.isNotEmpty;
}

/// Runs [job], which is refused while the account is in another team workout: then asks to leave it.
Future<void> leavingTheOther(BuildContext context, Future<void> Function() job) async {
  final by = online!.current;
  try {
    await job();
  } on Problem catch (p) {
    if (p.code != 'too_many' || !context.mounted) rethrow;
    final sure = await confirm(
      context,
      title: 'Leave your other team workout?',
      body: 'You can be in one at a time.',
      action: 'Leave it',
      cancel: 'Stay in it',
    );
    // The question was asked of whoever was signed in then.
    if (!sure || !identical(by, online!.current)) return;
    await team!.leaveCurrent();
    await job();
  }
}

/// Shows what one would join, by a [code] or an invitation: from a link, or from People.
Future<void> openJoin(BuildContext context, {String? code, String? invited}) async {
  if (!await readyForTeam(context) || !context.mounted) return;
  final Preview preview;
  try {
    preview = await team!.look(code: code, invited: invited);
  } on Problem catch (p) {
    if (p.code != 'not_found') rethrow;
    throw Problem('bad_plan', message: 'You can’t join with that any more. Ask for a new code.');
  }
  if (!context.mounted) return;
  await Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => JoinPage(preview, code: code, invited: invited),
    ),
  );
}
