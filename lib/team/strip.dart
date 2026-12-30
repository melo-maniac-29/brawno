/// The others, in a slim strip over the running workout.
library;

import 'dart:math' show max;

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
      who = _People(session, others);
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

/// The others side by side, each whole: in words while there are one or two, else as letters and one
/// short state, where whoever just finished a set says a little more.
class _People extends StatelessWidget {
  const _People(this.session, this.others);
  final TeamSession session;
  final List<TeamMember> others;

  /// The widths of someone in short, of someone in words among those, and of "+2".
  static const _short = 56.0, _words = 150.0, _more = 44.0;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 4),
    child: LayoutBuilder(
      builder: (context, box) {
        if (others.length < 3) {
          return Row(children: [for (final m in others) Expanded(child: _Person(session, m))]);
        }
        final space = box.maxWidth;
        int fit(double room) => max(0, room ~/ _short);
        var shown = others.length * _short <= space ? others.length : fit(space - _more);
        final news = others.where((m) => m.id == session.news).firstOrNull;
        var inWords = false;
        if (news != null) {
          var beside = others.length - 1;
          if (_words + beside * _short > space) beside = fit(space - _words - _more);
          // Never so much for one that fewer than three are seen.
          if (beside >= 2) (shown, inWords) = (beside + 1, true);
        }
        final seen = others.take(shown).toList();
        // Whoever has news is in sight, in words or not.
        if (news != null && !seen.contains(news)) seen.last = news;
        final hidden = others.length - seen.length;
        return Row(
          children: [
            for (final m in seen)
              if (inWords && m == news)
                Expanded(child: _Person(session, m))
              else
                SizedBox(width: _short, child: _Person(session, m, short: true)),
            if (hidden > 0)
              SizedBox(
                width: _more,
                height: 56,
                child: TextButton(
                  onPressed: () => openTeamSheet(context),
                  style: TextButton.styleFrom(padding: EdgeInsets.zero, foregroundColor: context.colors.ink),
                  child: Text('+$hidden', semanticsLabel: '$hidden more'),
                ),
              ),
          ],
        );
      },
    ),
  );
}

class _Person extends StatelessWidget {
  _Person(this.session, this.member, {this.short = false}) : super(key: ValueKey(member.id));
  final TeamSession session;
  final TeamMember member;
  final bool short;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme.bodySmall!;
    final exercise = member.n == 0
        ? member.name
        : shortName(nameOfExercise(session, member.state), session.exerciseNames);
    final progress = progressOf(session, member);
    final away = session.away(member);
    final full = member.n == 0 ? '' : '${nameOfExercise(session, member.state)}, ';
    final letters = Letters(member.name, finished: member.state.finished, away: away);
    return Semantics(
      button: true,
      label: '${member.name}: $full$progress${away ? ', away' : ''}',
      excludeSemantics: true,
      onTap: () => openPerson(context, member.id),
      child: InkWell(
        onTap: () => openPerson(context, member.id),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: short
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(2, 2, 2, 0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      letters,
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(shortOf(session, member), style: text.copyWith(color: c.dim)),
                      ),
                    ],
                  ),
                )
              : Padding(
                  padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
                  child: Row(
                    spacing: 8,
                    children: [
                      letters,
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              exercise,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.copyWith(fontWeight: FontWeight.w700),
                            ),
                            Text(
                              away ? 'Away' : progress,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.copyWith(color: c.dim),
                            ),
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
