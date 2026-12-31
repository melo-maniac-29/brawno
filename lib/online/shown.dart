/// What a profile shows of one's training: three graphs, each worked out on the phone and sent whole.
///
/// The year and the one exercise hold only weeks that are over, so that nobody who looks every evening
/// learns on which day somebody trained. They are therefore sent once a week has ended. "My week" says
/// where one is, and only friends get it.
library;

import 'dart:async';
import 'dart:convert';

import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/progress/year.dart';
import 'package:fit_app/share/load.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme, Week;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/week/week.dart';
import 'package:flutter/widgets.dart' show StringCharacters;

/// Who sees a graph. The week is never for anyone.
enum Audience { nobody, friends, anyone }

enum Graph { year, lift, week }

typedef Data = Map<String, dynamic>;

const _weeks = 52, _months = 12, _nameBytes = 60;

/// The label of a change that only takes away, which goes before all else and is never given up.
const lessShownLabel = 'Showing less on your profile';
const _label = 'What people see';
const _weekly = 'Updating your profile';
const shownPath = '/v1/me/shown';

/// The whole of what is chosen and sent, as the service has it.
class Shown {
  const Shown({this.n = 0, this.who = const {}, this.data = const {}, this.mayName = false});

  Shown.fromJson(Data json)
    : n = json['n'] as int,
      who = {
        for (final g in Graph.values) g: Audience.values.byName((json[g.name] as Map?)?['for'] as String? ?? 'nobody'),
      },
      data = {
        for (final g in Graph.values)
          if ((json[g.name] as Map?)?['data'] case final Map<dynamic, dynamic> found) g: found.cast<String, dynamic>(),
      },
      mayName = json['may_name'] as bool? ?? false;

  /// Grows with every change.
  final int n;
  final Map<Graph, Audience> who;

  /// None where nobody sees it, or where there is nothing to show yet.
  final Map<Graph, Data> data;

  /// May my name be on friends' pictures.
  final bool mayName;

  Audience of(Graph g) => who[g] ?? Audience.nobody;
  bool get any => Graph.values.any((g) => of(g) != Audience.nobody);

  /// The person has said something at least once.
  bool get answered => n > 0;

  Data toJson() => {
    'n': n,
    for (final g in Graph.values)
      g.name: {'for': of(g).name, if (of(g) != Audience.nobody && data[g] != null) 'data': data[g]},
    'may_name': mayName,
  };

  Shown copy({int? n, Map<Graph, Audience>? who, Map<Graph, Data>? data, bool? mayName}) =>
      Shown(n: n ?? this.n, who: who ?? this.who, data: data ?? this.data, mayName: mayName ?? this.mayName);

  Shown withAudience(Graph g, Audience audience) => copy(who: {...who, g: audience});

  Shown withExercise(String id) => copy(
    data: {
      ...data,
      Graph.lift: {'exercise': id},
    },
  );

  /// Alike in everything but [n].
  bool sameAs(Shown other) => _plain(toJson()..remove('n')) == _plain(other.toJson()..remove('n'));

  bool widerThan(Shown other) =>
      (mayName && !other.mayName) || Graph.values.any((g) => of(g).index > other.of(g).index);

  bool narrowerThan(Shown other) => other.widerThan(this);
}

/// As text with every map in one order, to compare.
String _plain(Object? value) {
  Object? sorted(Object? v) => switch (v) {
    final Map<dynamic, dynamic> m => {for (final k in m.keys.cast<String>().toList()..sort()) k: sorted(m[k])},
    final List<dynamic> l => [for (final one in l) sorted(one)],
    _ => v,
  };
  return jsonEncode(sorted(value));
}

/// How many workouts in each of the last 52 weeks that are over. Null before the first such week,
/// and when nothing is left of it.
Data? yearData(List<DateTime> days, DateTime now) {
  final monday = weekStart(now);
  final counts = <DateTime, int>{};
  DateTime? first;
  for (final day in days) {
    final week = weekStart(day);
    if (!week.isBefore(monday)) continue;
    counts[week] = (counts[week] ?? 0) + 1;
    if (first == null || week.isBefore(first)) first = week;
  }
  if (first == null) return null;
  final last = DateTime(monday.year, monday.month, monday.day - 7);
  final weeks = [
    for (var i = _weeks - 1; i >= 0; i--)
      switch (DateTime(last.year, last.month, last.day - 7 * i)) {
        final week when week.isBefore(first) => '-',
        final week => '${(counts[week] ?? 0).clamp(0, 9)}',
      },
  ].join();
  return weeks.contains(RegExp('[1-9]')) ? {'weeks': weeks, 'to': dateText(last)} : null;
}

int _month(DateTime day) => day.year * 12 + day.month - 1;
String _monthText(int month) => '${month ~/ 12}-${'${month % 12 + 1}'.padLeft(2, '0')}';

/// The heaviest weight of each month for the reps done most, over the last year of weeks that are
/// over. Null without weights in two months.
Data? liftData(String exercise, List<ExerciseSession> sessions, DateTime now) {
  final monday = weekStart(now).millisecondsSinceEpoch;
  final sets = [
    for (final s in sessions)
      if (s.startedMs < monday && _month(dayOf(s.startedMs)) > _month(now) - _months)
        for (final (i, v) in s.sets.indexed)
          if (s.setTypes[i] != SetType.warmUp)
            if (v.reps case final reps? when reps >= 1 && reps <= 1000)
              if (v.weightGrams case final grams? when grams > 0 && grams <= 2000000)
                (month: _month(dayOf(s.startedMs)), reps: reps, grams: grams),
  ];
  if (sets.isEmpty) return null;
  final times = <int, int>{};
  for (final s in sets) {
    times[s.reps] = (times[s.reps] ?? 0) + 1;
  }
  // Done alike often, the fewer reps: the heavier work.
  final reps = times.keys.reduce((a, b) => times[a]! > times[b]! || times[a] == times[b] && a < b ? a : b);
  final heaviest = <int, int>{};
  for (final s in sets) {
    if (s.reps != reps) continue;
    if (s.grams > (heaviest[s.month] ?? 0)) heaviest[s.month] = s.grams;
  }
  if (heaviest.length < 2) return null;
  final months = heaviest.keys.toList()..sort();
  return {
    'exercise': exercise,
    'reps': reps,
    'from': _monthText(months.first),
    'weights': [for (var m = months.first; m <= months.last; m++) heaviest[m]],
  };
}

/// Characters that show nothing, or change the direction of the text around them: the service's list.
final _hidden = RegExp(
  r'[\u00ad\u034f\u061c\u115f\u1160\u17b4\u17b5\u180b-\u180f\u200b\u200e\u200f\u2028-\u202e\u2060-\u206f'
  r'\u2800\u3164\ufeff\uffa0\ufff9-\ufffb\u{13430}-\u{1343f}\u{1bca0}-\u{1bca3}\u{1d159}\u{1d173}-\u{1d17a}'
  r'\u{e0000}-\u{e007f}]',
  unicode: true,
);
final _blank = RegExp(r'[\s\u0000-\u001f\u007f-\u009f]+', unicode: true);

bool _joiner(int c) => c == 0x200c || c == 0x200d;
bool _supplement(int c) => c >= 0xe0100 && c <= 0xe01ef;
bool _selector(int c) => (c >= 0xfe00 && c <= 0xfe0f) || _supplement(c);
bool _visible(int c) => !_joiner(c) && !_selector(c) && !_blank.hasMatch(String.fromCharCode(c));

/// [text] without the joiners and selectors the service refuses where they stand.
String _placed(String text) {
  var letters = text.runes.toList();
  while (true) {
    final kept = <int>[];
    for (final (i, c) in letters.indexed) {
      final carried = i > 0 && _visible(letters[i - 1]);
      final joins =
          (carried || i > 0 && _selector(letters[i - 1])) && i + 1 < letters.length && _visible(letters[i + 1]);
      if (_joiner(c) && !joins) continue;
      if (_supplement(c) && !carried) continue;
      kept.add(c);
    }
    // One gone may leave the next one without its place.
    if (kept.length == letters.length) return String.fromCharCodes(kept);
    letters = kept;
  }
}

/// A workout's name as the service takes it: one line of letters that show, at most 60 bytes as it is
/// written in JSON, cut between letters.
String shortName(String name) {
  final line = name.replaceAll(_hidden, '').replaceAll(_blank, ' ').trim();
  var cut = '', bytes = 0;
  for (final letter in line.characters) {
    // Without the two quotation marks around it.
    bytes += utf8.encode(jsonEncode(letter)).length - 2;
    if (bytes > _nameBytes) break;
    cut += letter;
  }
  cut = _placed(cut.trim()).trim();
  return cut.runes.any(_visible) ? cut : 'Workout';
}

/// This week: each day with the workout planned or done, and how many were done.
Data weekData(List<DayPlan> days, Map<int, String> routines, List<WorkoutSummary> done, DateTime now) {
  final monday = weekStart(now);
  return {
    'of': dateText(monday),
    'days': [
      for (final day in days)
        () {
          final date = DateTime(monday.year, monday.month, monday.day + day.day);
          final here = [
            for (final w in done)
              if (dayOf(w.startedMs) == date) w,
          ]..sort((a, b) => a.startedMs - b.startedMs);
          final planned = routines[day.routineId];
          if (here.isEmpty && planned == null) return null;
          final name = planned != null && (here.isEmpty || day.plannedDone || here.any((w) => w.name == planned))
              ? planned
              : here.last.name;
          return {'name': shortName(name), 'done': here.length.clamp(0, 9)};
        }(),
    ],
  };
}

/// The exercises that can be drawn, those done in most weeks first, with what each would send.
Future<List<({Exercise exercise, Data data})>> liftChoices(DateTime now) async {
  final from = DateTime(now.year, now.month - _months + 1).millisecondsSinceEpoch;
  final found = <({Exercise exercise, Data data, int times})>[];
  for (final done in await store.mostDone(fromMs: from, limit: 30)) {
    final e = done.exercise;
    // Help is better when less, and one's own exercises have no name anywhere else.
    if (e.custom || (e.kind != Kind.weightReps && e.kind != Kind.bodyweightAdded)) continue;
    final sessions = await store.exerciseHistory(exerciseId: e.id, limit: 400, workOnly: true);
    final data = liftData(e.id, sessions, now);
    if (data == null) continue;
    // Counted without this week: which one is offered must not say that one trained today.
    final monday = weekStart(now).millisecondsSinceEpoch;
    found.add((
      exercise: e,
      data: data,
      times: sessions.where((s) => s.startedMs < monday && s.startedMs >= from).length,
    ));
  }
  found.sort((a, b) => a.times != b.times ? b.times - a.times : a.exercise.id.compareTo(b.exercise.id));
  return [for (final one in found) (exercise: one.exercise, data: one.data)];
}

/// What this phone's own history gives for each graph. [exercise] is the one chosen: where it cannot
/// be drawn there is nothing for it, never another one. With none chosen, the first of [lifts].
Future<Map<Graph, Data?>> ownGraphs(
  DateTime now, {
  String? exercise,
  List<({Exercise exercise, Data data})>? lifts,
}) async {
  final counted = await countedWorkouts(now);
  final choices = lifts ?? await liftChoices(now);
  final routines = {for (final r in await store.routines()) r.id: r.name};
  final chosen = exercise == null ? choices.firstOrNull : choices.where((l) => l.exercise.id == exercise).firstOrNull;
  final monday = weekStart(now);
  return {
    Graph.year: yearData([for (final w in counted) dayOf(w.startedMs)], now),
    Graph.lift: chosen?.data,
    Graph.week: weekData(await viewWeek(dayOf(now.millisecondsSinceEpoch)), routines, [
      for (final w in counted)
        if (!dayOf(w.startedMs).isBefore(monday)) w,
    ], now),
  };
}

bool _emptyWeek(Data? week) => week == null || (week['days'] as List).every((d) => d == null);

/// What was last kept of [Shown] on this phone, for the account signed in.
Shown? cachedShown(Online online) => switch (online.kept['shown']) {
  final Map<dynamic, dynamic> json => Shown.fromJson(json.cast<String, dynamic>()),
  _ => null,
};

/// The graphs whose numbers on the service came from this phone's history.
Set<Graph> _mine(Online online) => {
  for (final name in (online.kept['mine'] as List?) ?? const []) Graph.values.byName(name as String),
};

/// [chosen] with what there is to show put in. Where this phone has nothing and never had, what
/// another phone of the account sent stays.
Future<({Shown shown, Set<Graph> mine})> _filled(Online online, Shown chosen, DateTime now) async {
  final local = await ownGraphs(
    now,
    exercise: chosen.data[Graph.lift]?['exercise'] as String? ?? online.kept['exercise'] as String?,
  );
  final before = _mine(online);
  final data = <Graph, Data>{};
  final mine = <Graph>{};
  for (final g in Graph.values) {
    if (chosen.of(g) == Audience.nobody) continue;
    final here = local[g];
    final kept = chosen.data[g];
    final nothing = g == Graph.week ? _emptyWeek(here) : here == null;
    if (!nothing) {
      data[g] = here!;
      mine.add(g);
    } else if (before.contains(g)) {
      if (g == Graph.week) data[g] = here!;
      mine.add(g);
    } else if (kept != null && kept.length > 1 && (g != Graph.week || kept['of'] == dateText(weekStart(now)))) {
      data[g] = kept;
    } else if (g == Graph.week) {
      data[g] = here!;
    }
  }
  return (shown: chosen.copy(data: data), mine: mine);
}

/// The exercise of what is shown stays the chosen one, also once nobody sees it any more.
Future<void> _keepExercise(Online online, SignIn by, Shown shown) async {
  if (shown.data[Graph.lift]?['exercise'] case final String id) await online.keep(by, 'exercise', id);
}

Future<void> _keep(Online online, SignIn by, Shown shown, Set<Graph> mine) async {
  await _keepExercise(online, by, shown);
  await online.keep(by, 'shown', shown.toJson());
  await online.keep(by, 'mine', [for (final g in mine) g.name]);
}

Future<List<Outgoing>> _queued(Online online) async => [
  for (final c in await online.waiting())
    if (c.path == shownPath && c.failed == null) c,
];

/// Whether the person has yet to say that the training on this phone may be shown: something is
/// shown already, chosen before this sign-in, and the phone may hold someone else's training, or a
/// little of one's own.
bool mustAgree(Online online, Shown shown) => shown.any && online.kept['agreed'] != true;

/// The answer to "Show the training on this phone on your profile?", kept until signing out.
Future<void> agreeToShow(Online online, bool yes) async {
  if (online.current case final by?) {
    await online.keep(by, 'agreed', yes);
    await online.keep(by, 'asked', null);
    await online.keep(by, 'held', null);
  }
}

/// What is chosen as this phone knows it: from the service, or what was last kept where it cannot be
/// asked or a change still waits. Null when neither is there.
Future<Shown?> loadShown(Online online) async {
  final mine = online.hold();
  if (mine == null) return null;
  if ((await _queued(online)).isEmpty) {
    try {
      final shown = Shown.fromJson(await online.act(mine.by, 'GET', shownPath));
      await online.keep(mine.by, 'shown', shown.toJson());
      return shown;
    } on Problem catch (p) {
      // A service that does not know this yet: nothing of it is saved.
      if (p.code == 'not_found') {
        await online.keep(mine.by, 'shown', null);
        rethrow;
      }
    }
  }
  return mine.still() ? cachedShown(online) : null;
}

/// What to send of a queued choice, asked just before it goes. It keeps the `n` it was made with, so
/// that the service only takes away where something was chosen elsewhere meanwhile. Only where what
/// is stored is what this phone's own sending left, does it count on from there: after an answer that
/// was lost, or after the part of a choice that went first.
Future<String> shownToSend(Online online, SignIn by, String body) async {
  final stored = Shown.fromJson(await online.act(by, 'GET', shownPath));
  final asked = jsonDecode(body) as Data;
  final sent = [for (final one in (online.kept['sent'] as List?) ?? const []) one as String];
  if (sent.any((one) => _plain(jsonDecode(one)) == _plain(stored.toJson()))) asked['n'] = stored.n + 1;
  // What the service will keep if it does all of it, to know it by if its answer is lost.
  final left = (asked['n'] as int) > stored.n ? jsonEncode(_with(stored, asked).toJson()) : null;
  // The last few are enough: each was one try.
  await online.keep(by, 'sent', [...sent.skip(sent.length > 4 ? sent.length - 4 : 0), ?left]);
  return jsonEncode(asked);
}

/// The answer to what was sent is what there is. Where it differs, another phone of the account said
/// otherwise meanwhile: this one takes it over and sends nothing more until the person chooses again,
/// or a new week begins. A choice of which something was left out that way is told to them.
Future<void> shownAnswered(Online online, SignIn by, String label, String sent, Data answer) async {
  if (answer['n'] is! int) return;
  final kept = Shown.fromJson(answer), asked = jsonDecode(sent) as Data;
  final left = [for (final one in (online.kept['sent'] as List?) ?? const []) one as String].lastOrNull;
  final whole = left != null && _plain(jsonDecode(left)) == _plain(kept.toJson());
  if (_differs(asked, kept)) await online.keep(by, 'held', online.kept['week'] ?? '');
  if (label == _label) {
    final given = _with(kept, asked);
    final exercise = given.data[Graph.lift]?['exercise'], now = kept.data[Graph.lift]?['exercise'];
    if (given.widerThan(kept) || (exercise != null && now != null && exercise != now)) {
      await online.keep(by, 'dropped', true);
    }
  }
  // Another part of the same choice may still wait: it counts on from here.
  await online.keep(by, 'sent', whole ? [left] : null);
  await _keepExercise(online, by, kept);
  await online.keep(by, 'shown', kept.toJson());
}

/// Choosing and refreshing take turns: one that read before the other sent would send what was before.
Future<T> _inTurn<T>(Online online, Future<T> Function() work) async {
  while (online.showing != null) {
    await online.showing;
  }
  final done = Completer<void>();
  online.showing = done.future;
  try {
    return await work();
  } finally {
    online.showing = null;
    done.complete();
  }
}

/// Changes what is shown and sends it, or queues it. Throws the [Problem] the service gave, and one
/// named `offline` when nothing is known of what is shown and it cannot be asked.
Future<Sent> chooseShown(Online online, Shown Function(Shown) change, DateTime now) async {
  final sent = await _inTurn(online, () => _choose(online, change, now));
  if (sent == Sent.now && online.kept['asked'] == null && (cachedShown(online)?.any ?? false)) {
    await refreshShown(online, now);
  }
  return sent;
}

Future<Sent> _choose(Online online, Shown Function(Shown) change, DateTime now) async {
  final mine = online.hold();
  if (mine == null) throw Problem('signed_out');
  await online.keep(mine.by, 'week', dateText(weekStart(now)));
  // What still waits goes first, as it was made.
  if ((await _queued(online)).isNotEmpty) await online.flush();
  final waiting = await _queued(online);
  Shown? base;
  if (waiting.isEmpty) {
    try {
      base = Shown.fromJson(await online.act(mine.by, 'GET', shownPath));
    } on Problem catch (p) {
      if (p.code == 'not_found') await online.keep(mine.by, 'shown', null);
      if (p.code != 'offline') rethrow;
    }
  }
  if (!mine.still()) throw Problem('signed_out');
  base ??= cachedShown(online);
  // Nothing is sent by a phone that does not know what is chosen.
  if (base == null) throw Problem('offline');
  final next = change(base);
  // One more than the last answer, never a time: what was said meanwhile elsewhere is not undone. A
  // choice made while another waits counts no further than that one did.
  final n = waiting.isEmpty ? base.n + 1 : (jsonDecode(waiting.first.body) as Data)['n'] as int;
  final taken = _taken(base, next);
  final picked = next.data[Graph.lift]?['exercise'] != base.data[Graph.lift]?['exercise'];
  // Whether more of one's training is asked to be shown, or other training.
  final gives =
      Graph.values.any((g) => next.of(g).index > base!.of(g).index) || picked && next.of(Graph.lift) != Audience.nobody;
  if (gives) {
    if (mustAgree(online, base)) throw Problem('ask_first');
    await online.keep(mine.by, 'agreed', true);
  }
  if (picked) await _keepExercise(online, mine.by, next);
  final before = cachedShown(online);
  await online.keep(mine.by, 'held', null);

  Future<Sent> send(String label, Data body) async {
    try {
      return await online.change(label, 'PUT', shownPath, body: body, account: mine.account);
    } on Problem {
      await online.keep(mine.by, 'shown', before?.toJson());
      rethrow;
    }
  }

  List<Outgoing> labelled(bool less) => [
    for (final c in waiting)
      if ((c.label == lessShownLabel) == less) c,
  ];

  // My name on friends' pictures is nothing of my training: it goes alone too.
  if (!gives && taken.isEmpty && next.mayName != base.mayName) {
    await online.keep(mine.by, 'shown', next.copy(n: n).toJson());
    return send(_label, {'n': n, 'may_name': next.mayName});
  }

  // What only takes away goes alone and before all else: nothing else there is can have it refused.
  if (taken.isNotEmpty && !gives) {
    final body = <String, dynamic>{for (final old in labelled(true)) ...jsonDecode(old.body) as Data, ...taken, 'n': n};
    final given = [for (final old in labelled(false)) Shown.fromJson(jsonDecode(old.body) as Data)];
    for (final old in waiting) {
      await online.dismiss(old);
    }
    await online.keep(mine.by, 'shown', next.copy(n: n).toJson());
    // What is shown more narrowly, not hidden, has its numbers sent anew.
    if (taken.values.any((part) => part is Map && part['for'] != 'nobody')) await online.keep(mine.by, 'asked', null);
    final sent = await send(lessShownLabel, body);
    // What was given and still waits goes on waiting, without what has been taken back.
    for (final was in given) {
      final lower = was.copy(
        who: {for (final g in Graph.values) g: taken.containsKey(g.name) ? next.of(g) : was.of(g)},
        mayName: was.mayName && !taken.containsKey('may_name'),
      );
      try {
        await send(_label, lower.toJson());
      } on Problem {
        // What takes away has gone; the rest was refused and is as before.
      }
    }
    return sent;
  }

  if (!gives) return Sent.now;

  final filled = await _filled(online, next, now);
  final shown = filled.shown.copy(n: n);
  if (!mine.still()) throw Problem('signed_out');
  for (final old in labelled(false)) {
    await online.dismiss(old);
  }
  await _keep(online, mine.by, shown, filled.mine);
  return send(_label, shown.toJson());
}

/// Sends anew what is shown if it has changed: once a week has ended for the year and the exercise,
/// as it happens for the week. Asks the service nothing while nobody is shown anything, but once a
/// week, since another phone may have chosen. Never throws.
Future<void> refreshShown(Online online, DateTime now) => _inTurn(online, () => _refresh(online, now));

Future<void> _refresh(Online online, DateTime now) async {
  final mine = online.hold();
  if (mine == null || !online.adult) return;
  try {
    final monday = dateText(weekStart(now));
    await online.keep(mine.by, 'week', monday);
    // Held for the week in which it was answered otherwise. It asks first in any case.
    if (online.kept['held'] == monday) return;
    final cached = cachedShown(online);
    if (online.kept['asked'] == monday) {
      if (cached == null || !cached.any || mustAgree(online, cached)) return;
      if ((await _filled(online, cached, now)).shown.sameAs(cached)) return;
    }
    // What waits goes first; the next time finds it sent.
    if ((await _queued(online)).isNotEmpty) return;
    final server = Shown.fromJson(await online.act(mine.by, 'GET', shownPath));
    if (mustAgree(online, server)) {
      // What is there stays as it is.
      await online.keep(mine.by, 'shown', server.toJson());
      await online.keep(mine.by, 'asked', monday);
      return;
    }
    final filled = await _filled(online, server, now);
    if (!mine.still()) return;
    final next = server.any && !filled.shown.sameAs(server) ? filled.shown.copy(n: server.n + 1) : null;
    await _keep(online, mine.by, next ?? server, filled.mine);
    await online.keep(mine.by, 'asked', monday);
    if (next != null) await online.change(_weekly, 'PUT', shownPath, body: next.toJson(), account: mine.account);
  } on Problem {
    // Tried again the next time.
  }
}

/// The parts of [to] that show less than in [from], as they are sent alone.
Data _taken(Shown from, Shown to) => {
  for (final g in Graph.values)
    if (to.of(g).index < from.of(g).index) g.name: {'for': to.of(g).name},
  if (from.mayName && !to.mayName) 'may_name': false,
};

/// [stored] with the parts that [body] has in their place; a part it has not stays.
Shown _with(Shown stored, Data body) => Shown.fromJson({...stored.toJson(), ...body});

/// Whether [answer] has something else where [asked] says something.
bool _differs(Data asked, Shown answer) {
  final has = answer.toJson();
  for (final g in Graph.values) {
    if (asked[g.name] case final Map<dynamic, dynamic> part) {
      final other = has[g.name] as Map;
      if (part['for'] != other['for']) return true;
      if (part['data'] != null && _plain(part['data']) != _plain(other['data'])) return true;
    }
  }
  return asked['may_name'] != null && asked['may_name'] != has['may_name'];
}

/// The year of a profile as it stands for the one looking at [now]: weeks after the last one sent are
/// empty, and this week is there only with [week]. Null when nothing is left.
YearMarksData? yearSeen(Data year, Data? week, DateTime now) {
  final monday = weekStart(now);
  final last = DateTime(monday.year, monday.month, monday.day - 7);
  final to = DateTime.tryParse(year['to'] as String);
  final weeks = year['weeks'] as String;
  if (to == null) return null;
  // Counted in UTC, where every day has 24 hours.
  final late =
      DateTime.utc(last.year, last.month, last.day).difference(DateTime.utc(to.year, to.month, to.day)).inDays ~/ 7;
  if (late < 0 || late >= weeks.length) return null;
  final counts = [
    for (final c in weeks.substring(late).split('')) c == '-' ? null : int.parse(c),
    for (var i = 0; i < late; i++) 0,
  ];
  final shown = counts.skipWhile((n) => n == null).map((n) => n ?? 0).toList();
  if (!shown.any((n) => n > 0)) return null;
  final running = week != null && week['of'] == dateText(monday);
  if (running) shown.add(_done(week));
  return YearMarksData.seen(
    shown.length > _weeks ? shown.sublist(shown.length - _weeks) : shown,
    monday,
    running: running,
  );
}

int _done(Data week) =>
    (week['days'] as List).fold(0, (sum, day) => sum + (day == null ? 0 : (day as Map)['done'] as int));

/// The months of an exercise that have a weight, oldest first; [ago] is how many months before [now].
List<({int month, int grams})> liftPoints(Data lift) {
  final from = (lift['from'] as String).split('-').map(int.parse).toList();
  final first = from[0] * 12 + from[1] - 1;
  return [
    for (final (i, grams) in (lift['weights'] as List).indexed)
      if (grams != null) (month: first + i, grams: grams as int),
  ];
}

/// Whether an exercise last done in [lift] is still shown at [now].
bool liftKept(Data lift, DateTime now) => liftPoints(lift).last.month > _month(now) - _months;

String _spoken(String text) => text.replaceAll(RegExp(r' kg$'), ' kilograms').replaceAll(RegExp(r' lb$'), ' pounds');

/// "Barbell deadlift, from 90 kilograms in January to 140 kilograms now."
String liftSays(String name, Data lift, DateTime now, {bool pounds = false, bool added = false}) {
  final points = liftPoints(lift);
  final plus = added ? 'plus ' : '';
  String weight(int grams) => _spoken('$plus${formatWeight(grams, pounds: pounds)} ${weightUnit(pounds: pounds)}');
  String month(int m) => monthName(DateTime(m ~/ 12, m % 12 + 1), now);
  final last = points.last;
  final end = last.month == _month(now) ? 'now' : 'in ${month(last.month)}';
  return '$name, from ${weight(points.first.grams)} in ${month(points.first.month)} '
      'to ${weight(last.grams)} $end.';
}

String _list(List<String> words) =>
    words.length < 2 ? words.join() : '${words.sublist(0, words.length - 1).join(', ')} and ${words.last}';

/// "This week: Monday and Tuesday done, Friday planned. Upper body today, done."
String weekSays(Data week, DateTime now) {
  final days = week['days'] as List;
  final done = <String>[], planned = <String>[];
  for (final (i, day) in days.indexed) {
    if (day == null) continue;
    (((day as Map)['done'] as int) > 0 ? done : planned).add(weekdayNames[i]);
  }
  final said = [if (done.isNotEmpty) '${_list(done)} done', if (planned.isNotEmpty) '${_list(planned)} planned'];
  final today = days[now.weekday - 1] as Map?;
  return [
    'This week: ${said.isEmpty ? 'nothing yet' : said.join(', ')}.',
    if (today != null) '${today['name']} today${(today['done'] as int) > 0 ? ', done' : ''}.',
  ].join(' ');
}
