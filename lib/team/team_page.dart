/// "Train together": the one door to team workouts. Start one, or get into someone else's.
library;

import 'dart:async';

import 'package:fit_app/app.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/edit_profile_page.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/sign_in.dart';
import 'package:fit_app/team/beside.dart';
import 'package:fit_app/team/invite_page.dart';
import 'package:fit_app/team/join_page.dart';
import 'package:fit_app/team/session.dart';
import 'package:fit_app/team/wire.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/open_workout.dart';
import 'package:flutter/services.dart';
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
      under: 'Others see your reps, not your weights.',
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
            : Navigator.push(context, MaterialPageRoute<void>(builder: (_) => TeamPage(routine: routine)));
        if (quiet) return QuietAction(label, open);
        return Padding(
          padding: padding,
          child: SlantButton(label, open, wide: true, icon: Icons.group_outlined),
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

/// True when the account may train with others: adult and with a name, asking for either if need be.
Future<bool> readyForTeam(BuildContext context) async {
  if (!await ensureSignedIn(context, _whySignIn) || !context.mounted) return false;
  if (!online!.adult) return false;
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

class TeamPage extends StatefulWidget {
  const TeamPage({super.key, this.routine, this.code});
  final Startable? routine;

  /// From a link: looked up at once.
  final String? code;

  @override
  State<TeamPage> createState() => _TeamPageState();
}

class _TeamPageState extends State<TeamPage> {
  late final _code = TextEditingController(text: widget.code);
  var _busy = false;
  List<TeamInvite> _invites = const [];

  @override
  void initState() {
    super.initState();
    online!.addListener(_loadInvites);
    _loadInvites();
    if (widget.code != null) WidgetsBinding.instance.addPostFrameCallback((_) => _look(code: widget.code));
  }

  @override
  void dispose() {
    online!.removeListener(_loadInvites);
    _code.dispose();
    super.dispose();
  }

  Future<void> _loadInvites() async {
    var found = const <TeamInvite>[];
    final by = online!.current;
    if (online!.signedIn && online!.adult) {
      try {
        found = await team!.invites();
      } on Problem {
        // The rest of the page works without them, and says why when used.
      }
    }
    // Another sign-in has asked for its own meanwhile.
    if (mounted && identical(by, online!.current)) setState(() => _invites = found);
  }

  /// One thing at a time, saying why when it does not work.
  Future<void> _once(Future<void> Function() job) async {
    if (_busy) return;
    setState(() => _busy = true);
    await attempt(context, job);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _start() => _once(() async {
    // Asked first, so that a workout is not started for nothing.
    if (!await readyForTeam(context) || !mounted) return;
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    beside?.stay();
    if (live.workout == null) {
      final id = await widget.routine!.save();
      if (!await live.start(id)) return;
      dataChanged.value++;
    }
    if (!mounted) return;
    try {
      await leavingTheOther(context, team!.start);
    } on Problem catch (p) {
      // The workout runs all the same.
      showNote(messenger, p.sentence);
      showTeamWorkout(navigator);
      return;
    }
    if (team!.attached) {
      showTeamWorkout(navigator);
      // Over the workout, once it is there.
      WidgetsBinding.instance.addPostFrameCallback((_) => openInvite(navigator.overlay!.context));
    }
  });

  Future<void> _look({String? code, String? invited}) => _once(() async {
    if (!await readyForTeam(context) || !mounted) return;
    final Preview preview;
    try {
      preview = await team!.look(code: code, invited: invited);
    } on Problem catch (p) {
      if (p.code != 'not_found') rethrow;
      throw Problem('bad_plan', message: 'You can’t join with that any more. Ask for a new code.');
    }
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => JoinPage(preview, code: code, invited: invited),
      ),
    );
    await _loadInvites();
  });

  Future<void> _decline(TeamInvite invite) => _once(() async {
    await team!.decline(invite.team);
    await _loadInvites();
  });

  @override
  Widget build(BuildContext context) => SubPage(
    top: const PageTop(back: true, title: 'Train together'),
    child: ListenableBuilder(
      listenable: Listenable.merge([online!, live]),
      builder: (context, _) {
        if (online!.signedIn && !online!.adult) {
          return ListView(
            children: const [
              Say('Team workouts are for people 18 and over. You can still share a plan and train side by side.'),
            ],
          );
        }
        final c = context.colors;
        final running = live.workout;
        final name = running != null ? null : widget.routine?.name;
        final empty = running != null && !running.exercises.any((e) => e.sets.isNotEmpty);
        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            const Say('See each other’s sets.'),
            for (final invite in _invites) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('${invite.from} invites you to train.'),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 16,
                      children: [
                        SlantButton('Have a look', () => _look(invited: invite.team)),
                        TextAction('Not now', () => _decline(invite)),
                      ],
                    ),
                  ],
                ),
              ),
            ],
            if (empty)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Text('To start one, first add an exercise to your workout.', style: TextStyle(color: c.dim)),
              )
            else if (running != null || name != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: MainButton(
                  running != null ? 'Start with this workout' : 'Start $name together',
                  _busy ? null : _start,
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Text(
                  'To start one, open a workout under Plans and tap With others.',
                  style: TextStyle(color: c.dim),
                ),
              ),
            const HideWeightsRow(),
            const SectionTitle('Join with a code'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  Semantics(
                    label: 'Code',
                    child: TextField(
                      controller: _code,
                      autocorrect: false,
                      enableSuggestions: false,
                      textCapitalization: TextCapitalization.characters,
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp('[a-zA-Z0-9 -]')),
                        LengthLimitingTextInputFormatter(12),
                      ],
                      style: Theme.of(context).textTheme.headlineSmall!.copyWith(letterSpacing: 2),
                      decoration: const InputDecoration(hintText: '8 characters'),
                      textInputAction: TextInputAction.go,
                      onSubmitted: (_) => _join(),
                    ),
                  ),
                  Align(alignment: Alignment.centerLeft, child: SlantButton('Join', _busy ? null : _join)),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );

  void _join() {
    final code = _code.text.replaceAll(RegExp('[ -]'), '');
    if (code.isEmpty) return showError(context, StateError('Type the code first.'));
    unawaited(_look(code: code));
  }
}
