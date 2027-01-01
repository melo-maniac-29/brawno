/// The others, in one line under the header of the running workout: the most useful sentence about
/// them. It opens the page "Together". Its height is set when the page opens, so that it never moves
/// the numbers or the button.
library;

import 'dart:async';
import 'dart:math';

import 'package:fit_app/ui/face.dart';
import 'package:fit_app/team/beside.dart';
import 'package:fit_app/team/session.dart';
import 'package:fit_app/team/wire.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Said where one is still alone in a team workout.
const nobodyElse = 'Nobody else yet. They can join at any time.';

/// The words change at most this often, fading over [_fade].
const _atMost = Duration(seconds: 3);
const _fade = 160;

/// The first name, or the whole one where another here has the same.
String calledIn(TeamSession session, TeamMember member) {
  String first(String name) => name.split(' ').first;
  final shared = session.others.where((m) => first(m.name) == first(member.name)).length > 1;
  return shared ? member.name : first(member.name);
}

/// The sets done at the exercise they are at, or at the last one they did.
int _doneThere(TeamState state) {
  final there = state.exercises.where((e) => e.slot == state.exercise).firstOrNull ?? state.exercises.lastOrNull;
  return there?.sets.length ?? 0;
}

String _where(TeamSession session, TeamMember member) {
  final state = member.state;
  final name = calledIn(session, member);
  if (session.away(member)) return '$name is away';
  if (member.n == 0) return '$name has joined';
  if (state.finished) return '$name is done';
  if (session.restLeft(state) > 0) return '$name rests';
  return state.of == 0 ? '$name is getting ready' : '$name is at set ${state.set + 1}';
}

/// What the line says while in a team workout.
String lineWords(TeamSession session) {
  if (session.elsewhere) return 'This is open on your other phone.';
  if (session.heard case final heard?) {
    final from = session.others.where((m) => m.id == heard.id).firstOrNull;
    return '${from == null ? heard.from : calledIn(session, from)}: ${heard.cheer.words}';
  }
  if (!session.connected) {
    // Before the first answer nothing was lost yet.
    return session.routine == null ? 'Connecting…' : 'Not connected. Your sets are safe on this phone.';
  }
  final others = session.others;
  if (others.where((m) => m.id == session.news).firstOrNull case final member?) {
    return '${calledIn(session, member)} did set ${_doneThere(member.state)}';
  }
  if (others.isEmpty) return nobodyElse;
  if (others.length < 3) return [for (final m in others) _where(session, m)].join(', ');
  final resting = others.where((m) => !session.away(m) && session.restLeft(m.state) > 0).length;
  return switch (resting) {
    0 => '${others.length} others',
    1 => '${others.length} others, 1 of them rests',
    _ when resting == others.length => '${others.length} others, all rest',
    _ => '${others.length} others, $resting of them rest',
  };
}

/// The cheer last read out, so that the next page does not read it again.
Object? _announced;

/// A cheer is announced, once.
void _announce(BuildContext context, TeamSession session) {
  final heard = session.heard;
  if (heard == null) {
    _announced = null;
    return;
  }
  if (_announced == heard) return;
  _announced = heard;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (context.mounted) {
      SemanticsService.sendAnnouncement(View.of(context), '${heard.from}: ${heard.cheer.words}', TextDirection.ltr);
    }
  });
}

/// Nothing without a team workout.
class TeamStrip extends StatelessWidget {
  const TeamStrip(this.open, {super.key});

  /// Opens the page "Together".
  final VoidCallback open;

  @override
  Widget build(BuildContext context) {
    final session = team;
    if (session == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: Listenable.merge([session, ?beside]),
      builder: (context, _) {
        if (beside?.leaving ?? false) return const SizedBox.shrink();
        if (session.attached) return _Line(session, open);
        final notice = session.notice;
        if (notice == null || (notice == youLeft && (beside?.saidLeft ?? false))) return const SizedBox.shrink();
        return _Note(notice, close: session.read);
      },
    );
  }
}

class _Line extends StatefulWidget {
  const _Line(this.session, this.open);
  final TeamSession session;
  final VoidCallback open;

  @override
  State<_Line> createState() => _LineState();
}

class _LineState extends State<_Line> {
  String? _words;

  /// While it runs, the words stay.
  Timer? _hold;

  /// For the end of someone's rest, which nothing else tells.
  Timer? _rest;

  @override
  void dispose() {
    _hold?.cancel();
    _rest?.cancel();
    super.dispose();
  }

  void _again() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    _announce(context, session);
    final next = lineWords(session);
    if (_words == null) {
      _words = next;
    } else if (next != _words && !(_hold?.isActive ?? false)) {
      _words = next;
      _hold = Timer(_atMost, _again);
    }
    final rests = [
      for (final m in session.others)
        if (session.restLeft(m.state) case final left when left > 0) left,
    ];
    _rest?.cancel();
    _rest = rests.isEmpty ? null : Timer(Duration(seconds: rests.reduce(min)), _again);
    final words = _words!;
    final c = context.colors;
    final others = session.others;
    final names = [for (final m in others) calledIn(session, m)];
    final style = AppType.text.copyWith(color: c.ink, height: 1.3);
    // Two lines of the words, whatever they are.
    final height = max(52.0, MediaQuery.textScalerOf(context).scale(style.fontSize!) * 1.3 * 2 + 12);
    return Semantics(
      container: true,
      button: true,
      label: [
        if (names.isNotEmpty) 'Training with ${_listed(names)}',
        words.replaceFirst(RegExp(r'\.$'), ''),
        'Opens Together.',
      ].join('. '),
      onTap: widget.open,
      excludeSemantics: true,
      child: InkWell(
        onTap: widget.open,
        child: SizedBox(
          height: height,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Row(
              spacing: 10,
              children: [
                // Large words leave the pictures no room.
                if (!isBigText(context))
                  for (final m in others.take(3)) pictureOf(m.avatar, m.id, 32),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: motion(context, _fade),
                    layoutBuilder: (current, earlier) =>
                        Stack(alignment: Alignment.centerLeft, children: [...earlier, ?current]),
                    child: Text(
                      words,
                      key: ValueKey(words),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: style,
                    ),
                  ),
                ),
                Glyph(Glyphs.forward, size: 16, color: c.ink),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _listed(List<String> names) =>
      names.length < 2 ? names.join() : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
}

/// On the rest page, where the line is not: the way to "Together", and a cheer as it comes in, which
/// is mostly to someone who rests.
class TogetherOnRest extends StatelessWidget {
  const TogetherOnRest(this.open, {super.key});
  final VoidCallback open;

  @override
  Widget build(BuildContext context) {
    final session = team;
    if (session == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: Listenable.merge([session, ?beside]),
      builder: (context, _) {
        if (!session.attached || (beside?.leaving ?? false)) return const SizedBox.shrink();
        _announce(context, session);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (session.heard != null) Text(lineWords(session), style: AppType.weight(600, 16)),
            QuietAction('Together', open),
          ],
        );
      },
    );
  }
}

/// One sentence about the team workout that is over, over the person's own.
class _Note extends StatelessWidget {
  const _Note(this.text, {required this.close});
  final String text;
  final VoidCallback close;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: context.colors.line)),
    ),
    padding: const EdgeInsets.fromLTRB(24, 4, 8, 4),
    child: Row(
      spacing: 8,
      children: [
        Expanded(
          child: Semantics(
            liveRegion: true,
            child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(text)),
          ),
        ),
        IconButton(tooltip: 'Close', color: context.colors.ink, onPressed: close, icon: const Glyph(Glyphs.close)),
      ],
    ),
  );
}
