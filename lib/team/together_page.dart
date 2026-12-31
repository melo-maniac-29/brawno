/// "Together": me first, then the others in the order they came, and one button, which is mine.
library;

import 'dart:async';

import 'package:fit_app/app.dart';
import 'package:fit_app/online/person_page.dart' show Initials;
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
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: BigButton(mine.label, () {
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
      if (session.others.isEmpty) words('Nobody else yet. They can join at any time.'),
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
        QuietAction('Leave the others', _leave),
        if (session.hosting) QuietAction('End it for everyone', _end),
      ]),
      if (session.unsent case final unsent?) words(unsent),
    ];
  }

  static String _sets(List<(Values, SetType)> sets, Kind kind) => sets.isEmpty
      ? ''
      : setsText(sets, kind, pounds: settings.value.pounds, miles: settings.value.miles).work.replaceAll('\n', ', ');

  /// Name, marks, where they are and what they have lifted, one under the other.
  static Widget _block(BuildContext context, {required Widget name, List<Mark>? marks, required List<String> lines}) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          name,
          if (marks != null && marks.isNotEmpty) SetMarks(marks),
          for (final (i, line) in lines.indexed)
            if (line.isNotEmpty)
              Text(line, style: AppType.text.copyWith(color: i == 0 ? null : context.colors.dim, height: 1.25)),
        ],
      );

  Widget _me(BuildContext context) {
    final current = live.current;
    final row = current?.$1;
    final at = current?.$2 ?? 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
      child: MergeSemantics(
        child: _block(
          context,
          name: Text('You', style: AppType.weight(700, 17)),
          marks: [
            for (final s in row?.sets ?? const <WorkoutSet>[])
              (warmup: s.setType == SetType.warmUp, done: s.doneAtMs != null, current: s.id == row!.sets[at].id),
          ],
          lines: [
            if (row != null) ...[
              setRow(row.sets, at),
              _sets([
                for (final s in row.sets)
                  if (s.doneAtMs != null) (s.values, s.setType),
              ], row.exercise.kind),
            ],
          ],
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
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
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
                  name: Row(
                    spacing: 12,
                    children: [
                      if (!isBigText(context)) Initials(member.name, size: 44),
                      Flexible(child: Text(name, style: AppType.weight(700, 17))),
                    ],
                  ),
                  marks: [
                    for (var i = 0; i < state.of; i++)
                      (
                        warmup: false,
                        done: state.finished || (done?.sets.length ?? 0) > i,
                        current: !state.finished && i == state.set,
                      ),
                  ],
                  lines: [shown, lifted],
                ),
              ),
            ),
          ),
          // To someone who rests or has just finished a set.
          if (cheerable && (rest > 0 || session.news == member.id))
            Wrap(
              spacing: 32,
              children: [
                for (final cheer in Cheer.values)
                  QuietAction(
                    cheer.words,
                    () => beside!.cheer(cheer, member.id),
                    says: 'Say ${cheer.words.replaceAll('!', '')} to $name',
                  ),
              ],
            ),
        ],
      ),
    );
  }

  static String _counted(int n) =>
      const {2: 'Two', 3: 'Three', 4: 'Four', 5: 'Five', 6: 'Six', 7: 'Seven', 8: 'Eight', 9: 'Nine'}[n] ?? '$n';
}
