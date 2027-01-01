/// What people see of one's training: three graphs, each with its own answer, all "Nobody" at first,
/// and whether friends may put one's name on their pictures.
library;

import 'package:fit_app/app.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/graphs.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/shown.dart';
import 'package:fit_app/progress/year.dart';
import 'package:fit_app/progress/year_marks.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' show Exercise, Kind;
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:material_ui/material_ui.dart';

/// What the page shows: [shown] is null when it cannot be known now, and [problem] says why.
typedef _Data = ({
  Shown? shown,
  String? problem,
  YearMarksData? year,
  Data? week,
  List<({Exercise exercise, Data data})> lifts,
  Exercise? without,
});

const _notNow = 'This is not possible right now. Please try again later.';

String whoSees(Audience a) => switch (a) {
  Audience.nobody => 'Nobody',
  Audience.friends => 'Friends',
  Audience.anyone => 'Anyone in Brawno',
};

/// Asks who sees [g], and hands a new answer to [change]. Opening the question sends nothing.
Future<void> askWhoSees(
  BuildContext context,
  DateTime Function() now,
  Graph g,
  Shown shown,
  Future<void> Function(Shown Function(Shown)) change, {
  Widget? shows,
}) async {
  final (title, about, answers) = switch (g) {
    Graph.year => (
      'Who sees your year?',
      'They see how many workouts you did in each week, once the week is over. Never the days or the times.',
      {Audience.nobody: null, Audience.friends: null, Audience.anyone: 'Helpful for a trainer'},
    ),
    Graph.week => (
      'Who sees your week?',
      'It shows when you are away from home, so only friends can see it. Someone you follow becomes a friend by '
          'following you back, and then sees it.',
      {Audience.nobody: null, Audience.friends: null},
    ),
    Graph.lift => (
      'Who sees this exercise?',
      'They see the heaviest weight of each month, from weeks that are over.',
      {Audience.nobody: null, Audience.friends: null, Audience.anyone: null},
    ),
  };
  final chosen = await chooseOption<Audience>(
    context,
    title: title,
    about: about,
    shows: shows,
    current: shown.of(g),
    options: [for (final MapEntry(:key, :value) in answers.entries) (key, null, whoSees(key), value)],
  );
  if (chosen != null && chosen != shown.of(g) && context.mounted) await change((s) => s.withAudience(g, chosen));
}

/// Makes the change, asking first where this phone's training takes the place of what is there, and
/// saying what did not go as chosen.
Future<void> changeShown(BuildContext context, DateTime Function() now, Shown Function(Shown) change) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final before = cachedShown(online!);
    Sent sent;
    try {
      sent = await chooseShown(online!, change, now());
    } on Problem catch (p) {
      if (p.code != 'ask_first' || !context.mounted || !await _agree(context)) rethrow;
      sent = await chooseShown(online!, change, now());
    }
    final after = cachedShown(online!);
    if (sent == Sent.later) {
      final less = before != null && after != null && after.narrowerThan(before);
      showNote(
        messenger,
        less ? 'It is deleted as soon as your phone is connected.' : 'It will be sent when you are connected.',
      );
    }
  } on Problem catch (p) {
    // Said no: nothing is sent, and nothing more is to be said.
    final said = switch (p.code) {
      'ask_first' => null,
      'not_found' => _notNow,
      'offline' => 'Connect to the internet first.',
      'name_needed' => 'Save your name in your profile first.',
      _ => p.sentence,
    };
    if (said != null) showNote(messenger, said);
  }
}

/// Asks once whether what is on this phone may take the place of what is there.
Future<bool> _agree(BuildContext context) async {
  final yes = await confirm(
    context,
    title: 'Show the training on this phone on your profile?',
    body:
        'Your profile already shows training that was chosen before you signed in here. After "Yes", what is on '
        'this phone takes its place.',
    action: 'Yes',
    cancel: 'No',
    takes: false,
  );
  await agreeToShow(online!, yes);
  return yes;
}

class SeePage extends StatefulWidget {
  const SeePage({super.key, this.now = DateTime.now});
  final DateTime Function() now;

  @override
  State<SeePage> createState() => _SeePageState();
}

class _SeePageState extends State<SeePage> {
  var _asked = 0;
  var _busy = false;

  /// Why a choice made on this phone was not saved, until chosen over.
  String? _dropped;

  Future<_Data> _load() async {
    final now = widget.now();
    Shown? shown;
    String? problem;
    try {
      shown = await loadShown(online!);
      if (shown == null) problem = 'Connect to the internet first.';
    } on Problem catch (p) {
      problem = p.code == 'not_found' ? _notNow : p.sentence;
    }
    final part = online!;
    if (shownDropped(part) case final why?) {
      _dropped = why;
      await forgetDropped(part);
      part.changed();
    }
    final lifts = await liftChoices(now);
    final own = await ownGraphs(now, lifts: lifts);
    final id = _picked(shown);
    return (
      shown: shown,
      problem: problem,
      year: own[Graph.year] == null ? null : yearSeen(own[Graph.year]!, null, now),
      week: own[Graph.week],
      lifts: lifts,
      without: id == null || lifts.any((l) => l.exercise.id == id) ? null : await _named(id),
    );
  }

  /// Null for an exercise of a newer app, which knows more of them.
  Future<Exercise?> _named(String id) async {
    try {
      return await store.exercise(id: id);
    } on Object {
      return null;
    }
  }

  /// The exercise chosen, if any: as it is shown, or else as this phone remembers it.
  String? _picked(Shown? shown) => shown?.data[Graph.lift]?['exercise'] as String? ?? chosenExercise(online!);

  Future<void> _change(Shown Function(Shown) change) async {
    if (_busy) return;
    _busy = true;
    try {
      await changeShown(context, widget.now, change);
    } finally {
      _busy = false;
      if (mounted) setState(() => _asked++);
    }
  }

  Future<void> _showThisPhone() async {
    if (!await _agree(context)) return;
    await refreshShown(online!, widget.now());
    online!.changed();
    if (mounted) setState(() => _asked++);
  }

  Future<void> _ask(Graph g, Shown shown, {Widget? shows}) =>
      askWhoSees(context, widget.now, g, shown, _change, shows: shows);

  /// The bars of the week, read aloud as the sentence a profile has.
  Widget _days(Data week) => Semantics(
    container: true,
    label: weekSays(week, widget.now()),
    excludeSemantics: true,
    child: Padding(padding: const EdgeInsets.fromLTRB(24, 4, 24, 8), child: weekBars(week, widget.now())),
  );

  /// Which exercise, and from there who sees it.
  Future<void> _askLift(Shown shown, List<({Exercise exercise, Data data})> lifts, String? now) async {
    final pounds = settings.value.pounds;
    String span(Exercise e, Data data) {
      final points = liftPoints(data);
      final plus = e.kind == Kind.bodyweightAdded ? '+' : '';
      return '$plus${formatWeight(points.first.grams, pounds: pounds)} to '
          '$plus${formatWeight(points.last.grams, pounds: pounds)} ${weightUnit(pounds: pounds)}';
    }

    final chosen = await chooseOption<String>(
      context,
      title: 'Which exercise?',
      about: lifts.isEmpty ? 'An exercise can be shown once it has weights in two months.' : null,
      current: now,
      options: [
        for (final l in lifts) (l.exercise.id, null, l.exercise.name, span(l.exercise, l.data)),
        ('', null, 'Who sees it', whoSees(shown.of(Graph.lift))),
      ],
    );
    if (chosen == null || !mounted) return;
    if (chosen.isNotEmpty) return _change((s) => s.withExercise(chosen));
    final seen = lifts.where((l) => l.exercise.id == now).firstOrNull;
    await _ask(
      Graph.lift,
      shown,
      shows: seen == null
          ? null
          : Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: LiftGraph(seen.data, seen.exercise, widget.now()),
            ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Loader(
        header: const PageHead(),
        of: _asked,
        load: _load,
        builder: (context, data) {
          final (:shown, :problem, :year, :week, :lifts, :without) = data;
          final dim = TextStyle(color: context.colors.dim);
          final picked = _picked(shown);
          final chosen = picked == null ? lifts.firstOrNull : lifts.where((l) => l.exercise.id == picked).firstOrNull;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageHead(),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 24),
                  children: [
                    const PageTitle('What people see'),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                      child: Text(
                        'Nobody sees your training until you say so. Friends are people you follow who follow you.',
                        style: dim,
                      ),
                    ),
                    if (_dropped case final why?)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            why.isEmpty
                                ? 'A choice made on this phone was not saved, because this was changed somewhere else '
                                      'in the meantime. Below is what is set now.'
                                : 'A choice made on this phone was not saved. $why Below is what is set now.',
                          ),
                        ),
                      ),
                    if (shown != null && mustAgree(online!)) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
                        child: Text(
                          'Nothing is sent from this phone. What is shown now stays as it is.',
                          style: AppType.say,
                        ),
                      ),
                      ValueRow('Show the training on this phone', forward: true, onTap: _showThisPhone),
                    ],
                    if (shown == null)
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(problem!, style: AppType.say),
                      )
                    else ...[
                      ValueRow(
                        'My year',
                        under: 'How many workouts in each week',
                        value: whoSees(shown.of(Graph.year)),
                        onTap: () => _ask(Graph.year, shown),
                      ),
                      if (year != null)
                        ExcludeSemantics(
                          child: Opacity(
                            opacity: shown.of(Graph.year) == Audience.nobody ? 0.45 : 1,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 24),
                              child: YearMarks(year.weeks, current: year.thisWeek, height: 34),
                            ),
                          ),
                        ),
                      ValueRow(
                        'One exercise over time',
                        under: without != null
                            ? 'Not enough of ${without.name} yet to draw it'
                            : chosen == null
                            ? 'You choose which'
                            : '${chosen.exercise.name}, month by month',
                        value: whoSees(shown.of(Graph.lift)),
                        onTap: () => _askLift(shown, lifts, picked ?? chosen?.exercise.id),
                      ),
                      ValueRow(
                        'My week',
                        under:
                            'Which days, and what is on today. Someone you follow becomes a friend by following '
                            'you back, and then sees it.',
                        value: whoSees(shown.of(Graph.week)),
                        onTap: () =>
                            _ask(Graph.week, shown, shows: week == null || !WeekGraph.has(week) ? null : _days(week)),
                      ),
                      SwitchRow(
                        'My name on friends’ pictures',
                        under: 'When you trained together',
                        value: shown.mayName,
                        onChanged: (on) => _change((s) => s.copy(mayName: on)),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}
