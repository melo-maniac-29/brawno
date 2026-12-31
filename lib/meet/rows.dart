/// Under People: who asks me to train, now or on a day, what was cancelled, and what is planned.
library;

import 'dart:async';

import 'package:fit_app/meet/meet.dart';
import 'package:fit_app/meet/meet_page.dart';
import 'package:fit_app/meet/notes.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/people_page.dart';
import 'package:fit_app/team/entry.dart';
import 'package:fit_app/team/session.dart';
import 'package:fit_app/team/wire.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:material_ui/material_ui.dart';

class MeetRows extends StatefulWidget {
  const MeetRows({super.key});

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
              PersonRow(
                _named(invite.from),
                under: 'Invites you to train now',
                onTap: () => _look(invite),
                action: TextAction('Not now', () => _decline(invite), semanticLabel: 'Not now, ${invite.from}'),
              ),
            for (final meet in asked)
              PersonRow(
                meet.host,
                under: 'Asks you to train, ${whenWords(meet.next(now)!, now)}',
                onTap: () => _open(meet),
              ),
            for (final meet in gone)
              PersonRow(
                meet.host,
                under: cancelledWords(meet),
                action: TextAction('OK', () => part!.forget(meet.id), semanticLabel: 'OK, ${meet.title}'),
              ),
            if (planned.isNotEmpty) ...[
              const SectionTitle('Planned'),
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
