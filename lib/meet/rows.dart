/// Under People: who asks me to train, now or on a day, what was cancelled, and what is planned.
library;

import 'dart:async';

import 'package:fit_app/meet/meet.dart';
import 'package:fit_app/meet/meet_page.dart';
import 'package:fit_app/meet/notes.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/people_page.dart';
import 'package:fit_app/online/push.dart';
import 'package:fit_app/team/entry.dart';
import 'package:fit_app/team/session.dart';
import 'package:fit_app/team/wire.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/face.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:material_ui/material_ui.dart';

class MeetRows extends StatefulWidget {
  const MeetRows({super.key, this.between = const []});

  /// What stands between what waits for an answer and what is planned.
  final List<Widget> between;

  @override
  State<MeetRows> createState() => _MeetRowsState();
}

class _MeetRowsState extends State<MeetRows> {
  /// Running team workouts one is asked into.
  List<TeamInvite> _invites = const [];
  var _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(meets?.sync(force: true));
    online!.addListener(_load);
    unawaited(_load());
  }

  @override
  void dispose() {
    online?.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    var found = const <TeamInvite>[];
    final by = online!.current;
    if (team != null && online!.signedIn && online!.adult) {
      try {
        found = await team!.invites();
      } on Problem {
        // The rest of the page works without them.
      }
    }
    if (mounted && identical(by, online!.current)) setState(() => _invites = found);
  }

  Future<void> _once(Future<void> Function() job) async {
    if (_busy) return;
    _busy = true;
    await attempt(context, job);
    _busy = false;
  }

  Future<void> _look(TeamInvite invite) => _once(() async {
    await openJoin(context, invited: invite.team);
    await _load();
  });

  Future<void> _decline(TeamInvite invite) => _once(() async {
    await team!.decline(invite.team);
    await _load();
  });

  Future<void> _answer(Meet meet, bool yes) => _once(() async {
    final messenger = ScaffoldMessenger.of(context);
    if (await meets!.answer(meet, yes: yes) == Sent.later) showNote(messenger, 'Sent when you are back.');
    if (yes && mounted) await askForAlerts(context);
  });

  Person _named(String name) => Person(id: '', handle: null, name: name);

  void _open(Meet meet) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => MeetPage(meet.id)));

  @override
  Widget build(BuildContext context) {
    // Invitations to a running workout stand here with or without planned ones.
    final part = meets;
    final me = part?.me ?? '';
    return ListenableBuilder(
      listenable: part ?? online!,
      builder: (context, _) {
        final now = DateTime.fromMillisecondsSinceEpoch(live.now());
        final all = part?.all ?? const <Meet>[];
        final ahead = all.where((m) => !m.cancelled && m.next(now) != null);
        final asked = ahead.where((m) => m.answerOf(me) == 'seen').toList();
        final planned = ahead.where((m) => m.answerOf(me) == 'host' || m.answerOf(me) == 'yes').toList();
        final gone = all.where((m) => m.cancelled).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (part?.notice case final words?) ...[
              Nobody(words),
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: TextAction('OK', part!.read),
                ),
              ),
            ],
            if ((part?.unavailable ?? false)) const Nobody('Planned workouts are not there yet. Update later.'),
            for (final invite in _invites)
              Waits(
                title: '${invite.from.isEmpty ? 'Someone' : invite.from} asks you to train',
                under: 'Right now',
                yes: ('See it', () => _look(invite), 'See what ${invite.from} asks'),
                no: ('Not this time', () => _decline(invite), 'Not this time, ${invite.from}'),
              ),
            for (final meet in asked)
              Waits(
                face: pictureOf(meet.host.avatar, meet.host.id, 48),
                title: '${meet.host.name} asks you to train',
                under: '${meet.title}, ${whenWords(meet.next(now)!, now)}',
                onTap: () => _open(meet),
                yes: ('I am in', () => _answer(meet, true), 'I am in, ${meet.title} with ${meet.host.name}'),
                no: (
                  'Not this time',
                  () => _answer(meet, false),
                  'Not this time, ${meet.title} with ${meet.host.name}',
                ),
              ),
            for (final meet in gone)
              Waits(
                title: meet.host.name,
                under: cancelledWords(meet),
                yes: ('OK', () => part!.forget(meet.id), 'OK, ${meet.title}'),
              ),
            ...widget.between,
            if (planned.isNotEmpty) ...[
              const SectionTitle('Coming up'),
              for (final meet in planned)
                PersonRow(
                  meet.hostedBy(me) ? _named(meet.title) : meet.host,
                  under: '${meet.hostedBy(me) ? '' : '${meet.title}, '}${whenWords(meet.next(now)!, now)}',
                  onTap: () => _open(meet),
                ),
            ],
          ],
        );
      },
    );
  }
}

/// What waits for an answer, on the one soft shape of the page: what it is, and the answer under it.
/// A tap on the words opens the whole of it.
class Waits extends StatelessWidget {
  const Waits({super.key, required this.title, required this.under, required this.yes, this.no, this.onTap, this.face});
  final String title, under;

  /// Who it is about.
  final Widget? face;

  /// The words, what they do, and what a screen reader says.
  final (String, VoidCallback, String) yes;
  final (String, VoidCallback, String)? no;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget button((String, VoidCallback, String) one, BigKind kind) =>
        BigButton(one.$1, one.$2, kind: kind, height: 50, says: one.$3);
    final first = button(yes, BigKind.main);
    final second = no == null ? null : button(no!, BigKind.level);
    // Two answers side by side have room for words a size smaller.
    final side = MediaQuery.textScalerOf(context).scale(1);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Material(
        color: c.up,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MergeSemantics(
              child: Semantics(
                button: onTap != null,
                child: InkWell(
                  onTap: onTap,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                    child: Row(
                      spacing: 14,
                      children: [
                        if (face case final face?) ExcludeSemantics(child: face),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(title, style: AppType.weight(600, 20).copyWith(height: 1.25)),
                              Text(under, style: AppType.small.copyWith(color: c.dim)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: second == null || isBigText(context)
                  ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8, children: [first, ?second])
                  : MediaQuery(
                      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(side * 0.85)),
                      child: Row(
                        spacing: 8,
                        children: [
                          Expanded(flex: 4, child: first),
                          Expanded(flex: 5, child: second),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
