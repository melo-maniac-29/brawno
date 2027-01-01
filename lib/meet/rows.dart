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
import 'package:fit_app/ui/dates.dart';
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
  const MeetRows({super.key, this.waiting = const [], this.between = const []});

  /// More that waits for an answer, under what is asked; told whether nothing stands over it.
  final List<Widget Function(bool first)> waiting;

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

  static String _with(List<String> names) => switch (names) {
    [] => 'Nobody has said yes yet',
    [final one] => 'With $one',
    [...final most, final last] => 'With ${most.join(', ')} and $last',
  };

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
        final waits = _invites.isNotEmpty || asked.isNotEmpty || gone.isNotEmpty || widget.waiting.isNotEmpty;
        var above = 0;
        bool first() => above++ == 0;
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
                first: first(),
                title: '${invite.from.isEmpty ? 'Someone' : invite.from} asks you to train',
                under: 'Right now',
                yes: ('See it', () => _look(invite), 'See what ${invite.from} asks'),
                no: ('Can’t make it', () => _decline(invite), 'Can’t make it, ${invite.from}'),
              ),
            for (final meet in asked)
              Waits(
                first: first(),
                face: pictureOf(meet.host.avatar, meet.host.id, 48),
                title: '${meet.host.name} asks you to train',
                under: '${meet.title}, ${whenWords(meet.next(now)!, now)}',
                onTap: () => _open(meet),
                yes: ('I’m in', () => _answer(meet, true), 'I’m in, ${meet.title} with ${meet.host.name}'),
                no: (
                  'Can’t make it',
                  () => _answer(meet, false),
                  'Can’t make it, ${meet.title} with ${meet.host.name}',
                ),
              ),
            for (final meet in gone)
              Waits(
                first: first(),
                title: meet.host.name,
                under: cancelledWords(meet),
                yes: ('OK', () => part!.forget(meet.id), 'OK, ${meet.title}'),
              ),
            for (final one in widget.waiting) one(first()),
            if (waits) const Padding(padding: EdgeInsets.symmetric(horizontal: 24), child: Divider()),
            ...widget.between,
            if (planned.isNotEmpty) ...[
              const SectionTitle('Coming up'),
              for (final (i, meet) in planned.indexed)
                PersonRow(
                  _named(meet.title),
                  leading: _At(meet.next(now)!, now),
                  under: _with(meet.withMe(me, meet.next(now)!)),
                  says: whenWords(meet.next(now)!, now),
                  line: i > 0,
                  onTap: () => _open(meet),
                ),
            ],
          ],
        );
      },
    );
  }
}

/// What waits for an answer, over a hairline: what it is, and the answer under it. A tap on the words
/// opens the whole of it.
class Waits extends StatelessWidget {
  const Waits({
    super.key,
    required this.title,
    required this.under,
    required this.yes,
    this.no,
    this.onTap,
    this.face,
    this.first = true,
  });
  final String title, under;

  /// Only the first of what waits has the main button.
  final bool first;

  /// Who it is about.
  final Widget? face;

  /// The words, what they do, and what a screen reader says.
  final (String, VoidCallback, String) yes;
  final (String, VoidCallback, String)? no;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    Widget button((String, VoidCallback, String) one, BigKind kind) =>
        BigButton(one.$1, one.$2, kind: kind, height: 48, says: one.$3);
    // Black, not orange: the page's one orange is its band.
    final agree = button(yes, first ? BigKind.ink : BigKind.level);
    final second = no == null ? null : button(no!, BigKind.level);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Divider(),
          MergeSemantics(
            child: Semantics(
              button: onTap != null,
              child: InkWell(
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.only(top: 20),
                  child: Row(
                    spacing: 16,
                    children: [
                      if (face case final face? when !isBigText(context)) ExcludeSemantics(child: face),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title, style: AppType.weight(600, 17)),
                            Text(under, style: AppType.small.copyWith(color: context.colors.dim)),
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
            padding: const EdgeInsets.only(top: 16, bottom: 20),
            child: second == null || isBigText(context)
                ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8, children: [agree, ?second])
                // Words a size smaller where the two stand side by side on a narrow phone.
                : MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1,
                    child: Row(
                      spacing: 12,
                      children: [
                        Expanded(child: agree),
                        Expanded(child: second),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// When a planned workout is, in the place of a face: "Sat" over "18:30".
class _At extends StatelessWidget {
  const _At(this.ms, this.now);
  final int ms;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final day = dayOf(ms);
    final ahead = DateTime.utc(day.year, day.month, day.day).difference(DateTime.utc(now.year, now.month, now.day));
    final dim = AppType.small.copyWith(color: context.colors.dim, fontSize: 13, height: 16 / 13);
    return SizedBox(
      width: PersonRow.face,
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.2,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              ahead.inDays < 7
                  ? weekdayNames[day.weekday - 1].substring(0, 3)
                  : '${day.day} ${monthName(day, day).substring(0, 3)}',
              maxLines: 1,
              softWrap: false,
              style: dim,
            ),
            Text(timeOfDayText(ms), maxLines: 1, softWrap: false, style: AppType.weight(600, 15)),
          ],
        ),
      ),
    );
  }
}
