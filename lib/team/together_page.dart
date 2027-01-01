/// "Together": me first, then the others in the order they came, and one button, which is mine.
library;

import 'dart:async';

import 'package:fit_app/app.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/ui/face.dart';
import 'package:fit_app/online/profile_page.dart' show keptProfile;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/team/beside.dart';
import 'package:fit_app/team/invite_page.dart';
import 'package:fit_app/team/session.dart';
import 'package:fit_app/team/sheets.dart';
import 'package:fit_app/team/strip.dart';
import 'package:fit_app/team/wire.dart';
import 'package:fit_app/team/words.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/workout/amount.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/open_workout.dart';
import 'package:fit_app/workout/set_name.dart';
import 'package:fit_app/workout/set_words.dart';
import 'package:material_ui/material_ui.dart';

/// What the button at the foot does: [set] is the one it saves, or null for going back.
typedef _Mine = ({String label, String? says, int? set});

/// The same as "Done" on my own page would do now.
_Mine _mine() {
  const _Mine back = (label: 'Back', says: null, set: null);
  final workout = live.workout;
  final current = live.current;
  if (workout == null || current == null || workout.hold != null || live.restLeft != null) return back;
  if (live.editing != null || live.openedExercise != null) return back;
  final (row, at) = current;
  final set = row.sets[at];
  if (row.skipped || set.doneAtMs != null) return back;
  if (row.section == Section.workout && needsWeight(row.exercise) && set.values.weightGrams == null) {
    return (label: 'Choose a weight', says: null, set: set.id);
  }
  if (isTimed(row.exercise, set.values)) return (label: 'Start', says: null, set: set.id);
  final number = setName(row.sets, at);
  String said(bool spoken) => [
    'Done',
    if (spoken && set.setType == SetType.warmUp) 'warm-up set',
    if (spoken && set.setType != SetType.warmUp && number.isNotEmpty) 'set ${number.split(' ')[1]}',
    setLine(row.exercise, set.values, spoken: spoken),
  ].where((part) => part.isNotEmpty).join(', ');
  return (label: said(false), says: said(true), set: set.id);
}

/// Pops with the id of the set to save, so that my own page saves it as its "Done" does.
class TogetherPage extends StatefulWidget {
  const TogetherPage({super.key});

  @override
  State<TogetherPage> createState() => _TogetherPageState();
}

class _TogetherPageState extends State<TogetherPage> {
  /// Counts the rests of the others down, only while one runs.
  Timer? _second;

  /// Whether the button said "Back" when last built. When it turns into one that saves a set, it
  /// takes no tap for a moment: the finger was on its way to "Back".
  var _wasBack = false;
  Timer? _settling;

  void _turned(bool back) {
    if (_wasBack && !back) {
      _settling?.cancel();
      _settling = Timer(settleTime, () {});
    }
    _wasBack = back;
  }

  @override
  void dispose() {
    _settling?.cancel();
    _second?.cancel();
    super.dispose();
  }

  void _count(TeamSession session) {
    _second?.cancel();
    _second = session.others.any((m) => session.restLeft(m.state) > 0)
        ? Timer(const Duration(seconds: 1), () {
            if (mounted) setState(() {});
          })
        : null;
  }

  /// Once, however often it is tapped.
  void _close([int? set]) {
    if (ModalRoute.of(context)!.isCurrent) Navigator.pop(context, set);
  }

  void _leave() {
    if (!ModalRoute.of(context)!.isCurrent) return;
    final messenger = ScaffoldMessenger.of(context);
    final held = beside!;
    Navigator.pop(context);
    final until = showNote(messenger, youLeft, undo: held.stay, only: (changes: held, holds: () async => held.leaving));
    held.leaveSoon(until: until);
  }

  Future<void> _end() async {
    final sure = await confirm(
      context,
      title: 'End it for everyone?',
      body: 'Everyone keeps their own workout.',
      action: 'End it',
      cancel: 'Go on training',
    );
    if (!sure || !mounted) return;
    if (await attempt(context, team!.end) && mounted) _close();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: ListenableBuilder(
        listenable: Listenable.merge([team!, beside!]),
        builder: (context, _) => LiveBuilder(
          builder: (context) {
            final session = team!;
            _count(session);
            final attached = session.attached && !beside!.leaving;
            final mine = _mine();
            _turned(mine.set == null);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PageHead(
                  action: attached && session.hosting && !session.elsewhere
                      ? QuietAction('Invite', () => openInvite(context))
                      : null,
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.only(bottom: 16),
                    children: [const PageTitle('Together'), ..._content(context, session, attached)],
                  ),
                ),
                pageFoot(
                  BigButton(mine.label, () {
                    if (!(_settling?.isActive ?? false)) _close(mine.set);
                  }, says: mine.says),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );

  List<Widget> _content(BuildContext context, TeamSession session, bool attached) {
    final c = context.colors;
    Widget words(String text) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
      child: Text(text, style: AppType.text.copyWith(color: c.dim)),
    );
    Widget actions(List<Widget> children) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Wrap(spacing: 32, children: children),
    );
    if (!attached) return [words(session.notice ?? over)];
    if (session.elsewhere) {
      return [
        words('This is open on your other phone.'),
        actions([QuietAction('Use this one', session.comeBack)]),
      ];
    }
    return [
      _me(context),
      for (final member in session.others) _person(context, session, member),
      const _Legend(),
      if (session.others.isEmpty) words(nobodyElse),
      const SizedBox(height: 8),
      actions([
        QuietAction(
          session.hideWeights ? 'Show my weights' : 'Hide my weights',
          () => session.hideWeights = !session.hideWeights,
        ),
        QuietAction(
          session.cheersOn ? 'Turn cheers off' : 'Turn cheers on',
          () => session.cheersOn = !session.cheersOn,
        ),
      ]),
      // Apart from the two switches above, so that neither is tapped for the other.
      const SizedBox(height: 40),
      actions([QuietAction('Leave the others', _leave)]),
      if (session.hosting) actions([QuietAction('End it for everyone', _end)]),
      if (session.unsent case final unsent?) words(unsent),
    ];
  }

  /// "22.5 kg, 8 times", or "22.5 kg: 8, 8 times": here no heading says what the numbers are.
  static String _sets(List<(Values, SetType)> sets, Kind kind) {
    if (sets.isEmpty) return '';
    final text = setsText(
      sets,
      kind,
      pounds: settings.value.pounds,
      miles: settings.value.miles,
    ).work.replaceAll('\n', ', ');
    final one = RegExp(r'^([^:]*): (\d+)$').firstMatch(text);
    if (one != null) return '${one[1]}, ${plural(int.parse(one[2]!), 'time')}';
    return RegExp(r': [\d, ]+$').hasMatch(text) ? '$text times' : text;
  }

  /// One person: face, name and what they do now, then their sets over the whole width.
  static Widget _block(
    BuildContext context, {
    required String name,
    required Widget face,
    required List<Mark> marks,
    required String now,
    required String lifted,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: [
      Row(
        spacing: 14,
        children: [
          if (!isBigText(context)) ExcludeSemantics(child: face),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: AppType.weight(600, 19).copyWith(height: 1.2)),
                if (now.isNotEmpty) Text(now, style: AppType.text.copyWith(height: 1.25)),
              ],
            ),
          ),
        ],
      ),
      if (marks.isNotEmpty) _Bars(marks),
      if (lifted.isNotEmpty) Text(lifted, style: AppType.text.copyWith(color: context.colors.dim, height: 1.25)),
    ],
  );

  Widget _me(BuildContext context) {
    final current = live.current;
    final row = current?.$1;
    final at = current?.$2 ?? 0;
    final me = keptProfile(online!);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      child: MergeSemantics(
        child: _block(
          context,
          name: 'You',
          face: pictureOf(me?.avatar ?? '', me?.id ?? online?.accountId ?? '', 56),
          marks: [
            for (final s in row?.sets ?? const <WorkoutSet>[])
              (warmup: s.setType == SetType.warmUp, done: s.doneAtMs != null, current: s.id == row!.sets[at].id),
          ],
          now: row == null ? '' : setRow(row.sets, at),
          lifted: row == null
              ? ''
              : _sets([
                  for (final s in row.sets)
                    if (s.doneAtMs != null) (s.values, s.setType),
                ], row.exercise.kind),
        ),
      ),
    );
  }

  Widget _person(BuildContext context, TeamSession session, TeamMember member) {
    final state = member.state;
    final name = calledIn(session, member);
    final away = session.away(member);
    final rest = away ? 0 : session.restLeft(state);
    final done = state.exercises.where((e) => e.slot == state.exercise).firstOrNull;
    final theirs = nameOfExercise(session, state);
    final myName = live.current?.$1.exercise.name;
    final myPlace = session.myPlace;
    final ahead = myName == null || myPlace == null ? 0 : state.exercise - myPlace;
    final of = 'set ${state.set + 1} of ${state.of}';
    final setOf = 'Set ${state.set + 1} of ${state.of}';
    final (String shown, String said) = switch (null) {
      _ when away => ('Away', 'away'),
      _ when member.n == 0 => ('Not started', 'not started'),
      _ when state.finished => ('Finished', 'finished'),
      _ when ahead >= 2 => ('${_counted(ahead)} exercises ahead', '${_counted(ahead)} exercises ahead'),
      _ when myName != null && theirs != myName && state.of > 0 => ('$theirs, $of', '$theirs, $of'),
      _ when rest > 0 => (
        'Rests, ${formatSeconds(rest)} left',
        '$of, rests, ${spokenTime(Duration(seconds: rest))} left',
      ),
      _ when state.of == 0 => ('Getting ready', 'getting ready'),
      _ => (setOf, of),
    };
    var lifted = done == null
        ? ''
        : _sets([
            for (final s in done.sets)
              (Values(weightGrams: s.weightG, reps: s.reps, durationS: s.seconds, distanceM: s.metres), SetType.normal),
          ], session.kindOf(done.slot, done.swapped, done.sets.firstOrNull ?? const TeamSet(0)));
    if (state.hideWeights && lifted.isNotEmpty) lifted = '$lifted. $name hides the weights';
    final spoken = lifted.replaceAll(RegExp(r'\bkg\b'), 'kilograms').replaceAll(RegExp(r'\blb\b'), 'pounds');
    final cheerable = session.cheersOn && session.connected && beside!.cheersLeft > 0;
    void open() => openPerson(context, member.id);
    return Padding(
      key: ValueKey(member.id),
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            button: true,
            label: [name, said, if (spoken.isNotEmpty) spoken].join(', '),
            onTap: open,
            excludeSemantics: true,
            child: InkWell(
              onTap: open,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: _block(
                  context,
                  name: name,
                  face: pictureOf(member.avatar, member.id, 56),
                  marks: [
                    for (var i = 0; i < state.of; i++)
                      (
                        warmup: false,
                        done: state.finished || (done?.sets.length ?? 0) > i,
                        current: !state.finished && i == state.set,
                      ),
                  ],
                  now: shown,
                  lifted: lifted,
                ),
              ),
            ),
          ),
          // To someone who rests or has just finished a set.
          if (cheerable && (rest > 0 || session.news == member.id))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final cheer in Cheer.values)
                    FilledButton(
                      onPressed: () => beside!.cheer(cheer, member.id),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(72, 48),
                        shape: const StadiumBorder(),
                        backgroundColor: context.colors.up,
                        foregroundColor: context.colors.ink,
                        elevation: 0,
                      ),
                      child: Text(cheer.words, semanticsLabel: 'Say ${cheer.words.replaceAll('!', '')} to $name'),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static String _counted(int n) =>
      const {2: 'Two', 3: 'Three', 4: 'Four', 5: 'Five', 6: 'Six', 7: 'Seven', 8: 'Eight', 9: 'Nine'}[n] ?? '$n';
}

/// What the colours of the bars mean, once, under the last of them.
class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        // One text, so that large words go on to a second line.
        child: Text.rich(
          TextSpan(
            children: [
              for (final (colour, word) in [(c.hot, 'Set done'), (c.ink, 'Now'), (c.planned, 'To come')]) ...[
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Container(
                    width: 20,
                    height: 8,
                    decoration: ShapeDecoration(color: colour, shape: const StadiumBorder()),
                  ),
                ),
                TextSpan(text: '  $word     '),
              ],
            ],
          ),
          style: AppType.small.copyWith(color: c.dim),
        ),
      ),
    );
  }
}

/// The sets as bars that share the width; a warm-up set counts for half.
class _Bars extends StatelessWidget {
  const _Bars(this.marks);
  final List<Mark> marks;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
      child: Row(
        spacing: 4,
        children: [
          for (final mark in marks)
            Expanded(
              flex: mark.warmup ? 1 : 2,
              child: Container(
                height: 14,
                decoration: ShapeDecoration(
                  color: mark.done
                      ? c.hot
                      : mark.current
                      ? c.ink
                      : c.planned,
                  shape: const StadiumBorder(),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
