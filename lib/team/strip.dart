/// The others, in a slim strip over the running workout.
library;

import 'package:fit_app/team/session.dart';
import 'package:fit_app/team/sheets.dart';
import 'package:fit_app/team/wire.dart';
import 'package:fit_app/team/words.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/shapes.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// Nothing without a team workout. It is told apart from the workout by a line under it.
class TeamStrip extends StatelessWidget {
  // Not const: it is drawn again with the workout around it, so that rests count down.
  // ignore: prefer_const_constructors_in_immutables
  TeamStrip({super.key});

  @override
  Widget build(BuildContext context) {
    final session = team;
    if (session == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        if (!session.attached) {
          final notice = session.notice;
          return notice == null ? const SizedBox.shrink() : _Note(notice, close: session.read);
        }
        if (session.elsewhere) {
          return _Note('This team workout is open on your other phone.', action: ('Use this one', session.comeBack));
        }
        return _strip(context, session);
      },
    );
  }

  Widget _strip(BuildContext context, TeamSession session) {
    final c = context.colors;
    final small = Theme.of(context).textTheme.bodySmall!.copyWith(color: c.dim);
    final others = session.others;
    final open = IconButton(
      tooltip: 'Team workout',
      color: c.ink,
      onPressed: () => openTeamSheet(context),
      icon: const Icon(Icons.group_outlined),
    );
    final Widget who;
    if (others.isEmpty) {
      who = Padding(
        padding: const EdgeInsets.only(left: 16),
        child: Wrap(
          spacing: 16,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(session.connected ? 'Only you so far.' : 'Connecting…', style: small),
            if (session.hosting) TextAction('Invite', () => openInvite(context)),
          ],
        ),
      );
    } else if (isBigText(context)) {
      // Large words leave no room for a row of people: one button to all of them.
      who = Padding(
        padding: const EdgeInsets.only(left: 16),
        child: TextAction(
          others.length == 1 ? 'With ${others.single.name}' : 'With ${others.length} others',
          () => openTeamSheet(context),
        ),
      );
    } else {
      // The end fades, so that someone cut off reads as more to scroll to.
      who = ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (box) => LinearGradient(
          colors: const [Colors.white, Colors.white, Colors.transparent],
          stops: [0, 1 - 24 / box.width, 1],
        ).createShader(box),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.only(left: 8, right: 16),
          child: Row(children: [for (final member in others) _Person(session, member)]),
        ),
      );
    }
    final heard = session.heard;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: who),
              open,
            ],
          ),
          if (heard != null)
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Text('${heard.from}: ${heard.cheer.words}', style: small.copyWith(color: c.ink)),
              ),
            ),
          if (others.isNotEmpty && !session.connected)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text('Connecting… your sets are saved on this phone.', style: small),
            ),
        ],
      ),
    );
  }
}

/// The two letters of someone, filled red once their work is done.
class Letters extends StatelessWidget {
  const Letters(this.name, {super.key, this.finished = false, this.away = false});
  final String name;
  final bool finished, away;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
      child: Container(
        width: 36,
        height: 36,
        alignment: Alignment.center,
        decoration: ShapeDecoration(color: finished ? c.hot : c.up2, shape: const SlantBorder(radius: 4)),
        child: Text(
          lettersOf(name),
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: finished ? Colors.white : (away ? c.dim : c.ink),
          ),
        ),
      ),
    );
  }
}

class _Person extends StatelessWidget {
  const _Person(this.session, this.member);
  final TeamSession session;
  final TeamMember member;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme.bodySmall!;
    final exercise = member.n == 0 ? member.name : nameOfExercise(session, member.state);
    final progress = progressOf(session, member);
    return Semantics(
      button: true,
      label: '${member.name}: ${member.n == 0 ? '' : '$exercise, '}$progress${session.away(member) ? ', away' : ''}',
      excludeSemantics: true,
      onTap: () => openPerson(context, member.id),
      child: InkWell(
        onTap: () => openPerson(context, member.id),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
            child: Row(
              spacing: 8,
              children: [
                Letters(member.name, finished: member.state.finished, away: session.away(member)),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 132),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        exercise,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.copyWith(fontWeight: FontWeight.w700),
                      ),
                      Text(progress, maxLines: 1, style: text.copyWith(color: c.dim)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One sentence about the team workout, over the person's own.
class _Note extends StatelessWidget {
  const _Note(this.text, {this.close, this.action});
  final String text;
  final VoidCallback? close;
  final (String, VoidCallback)? action;

  @override
  Widget build(BuildContext context) => Container(
    color: context.colors.up,
    padding: const EdgeInsets.fromLTRB(24, 4, 8, 4),
    child: Row(
      spacing: 8,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                liveRegion: true,
                child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(text)),
              ),
              if (action case (final label, final act)?) TextAction(label, act),
            ],
          ),
        ),
        if (close != null)
          IconButton(tooltip: 'Close', color: context.colors.ink, onPressed: close, icon: const Icon(Icons.close)),
      ],
    ),
  );
}
