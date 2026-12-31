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
import 'package:fit_app/ui/dates.dart';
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

String _who(Audience a) => switch (a) {
  Audience.nobody => 'Nobody',
  Audience.friends => 'Friends',
  Audience.anyone => 'Anyone in Brawno',
};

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
    final messenger = ScaffoldMessenger.of(context);
    try {
      final before = cachedShown(online!);
      Sent sent;
      try {
        sent = await chooseShown(online!, change, widget.now());
      } on Problem catch (p) {
        if (p.code != 'ask_first' || !mounted || !await _agree()) rethrow;
        sent = await chooseShown(online!, change, widget.now());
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
    } finally {
      _busy = false;
      if (mounted) setState(() => _asked++);
    }
  }

  /// Asks once whether what is on this phone may take the place of what is there.
  Future<bool> _agree() async {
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

  Future<void> _showThisPhone() async {
    if (!await _agree()) return;
    await refreshShown(online!, widget.now());
    online!.changed();
    if (mounted) setState(() => _asked++);
  }

  Future<void> _ask(
    Graph g,
    Shown shown,
    String title,
    String about,
    Map<Audience, String?> answers, {
    Widget? shows,
  }) async {
    final chosen = await chooseOption<Audience>(
      context,
      title: title,
      about: about,
      shows: shows,
      current: shown.of(g),
      options: [for (final MapEntry(:key, :value) in answers.entries) (key, null, _who(key), value)],
    );
    if (chosen != null && chosen != shown.of(g) && mounted) await _change((s) => s.withAudience(g, chosen));
  }

  Future<void> _askYear(Shown shown) => _ask(
    Graph.year,
    shown,
    'Who sees my year?',
    'They see how many workouts you did in each week, once the week is over. Never the days or the times.',
    {Audience.nobody: null, Audience.friends: null, Audience.anyone: 'Good for trainers'},
  );

  Future<void> _askWeek(Shown shown, Data? week) => _ask(
    Graph.week,
    shown,
    'Who sees my week?',
    'It says when you are out. That is why only friends can see it. Someone you follow becomes a friend by '
        'following you back, and then sees it.',
    {Audience.nobody: null, Audience.friends: null},
    shows: week == null || !WeekGraph.has(week) ? null : _days(week),
  );

  /// The bars of the week, read aloud as the sentence a profile has.
  Widget _days(Data week) => Semantics(
    container: true,
    label: weekSays(week, widget.now()),
    excludeSemantics: true,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 8),
      child: DayBars2([
        for (final (i, day) in (week['days'] as List).indexed)
          if (day != null)
            (day: weekdayNames[i], done: ((day as Map)['done'] as int) > 0, today: i == widget.now().weekday - 1),
      ], onTap: null),
    ),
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
        ('', null, 'Who sees it', _who(shown.of(Graph.lift))),
      ],
    );
    if (chosen == null || !mounted) return;
    if (chosen.isNotEmpty) return _change((s) => s.withExercise(chosen));
    final seen = lifts.where((l) => l.exercise.id == now).firstOrNull;
    await _ask(
      Graph.lift,
      shown,
      'Who sees it?',
      'They see the heaviest weight of each month, from weeks that are over.',
      {Audience.nobody: null, Audience.friends: null, Audience.anyone: null},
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
                            style: TextStyle(color: context.colors.hotText),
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
                        value: _who(shown.of(Graph.year)),
                        onTap: () => _askYear(shown),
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
                        value: _who(shown.of(Graph.lift)),
                        onTap: () => _askLift(shown, lifts, picked ?? chosen?.exercise.id),
                      ),
                      ValueRow(
                        'My week',
                        under:
                            'Which days, and what is on today. Someone you follow becomes a friend by following '
                            'you back, and then sees it.',
                        value: _who(shown.of(Graph.week)),
                        onTap: () => _askWeek(shown, week),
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
