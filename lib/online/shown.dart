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

/// Who looks at a profile: the rows of the table of who sees what in service/README.md.
enum Viewer { me, friend, adult, underOrOut, blocked }

/// Whether [who] gets a part that is for [part]. The service decides; this is the same rule, for "See it as".
bool maySee(Viewer who, Audience part) => switch (who) {
  Viewer.me => true,
  Viewer.friend => part != Audience.nobody,
  Viewer.adult => part == Audience.anyone,
  Viewer.underOrOut || Viewer.blocked => false,
};

typedef Data = Map<String, dynamic>;

const _weeks = 52, _months = 12, _nameBytes = 60;

/// How a choice that only takes away is named while it waits.
const lessShownLabel = 'Showing less on your profile';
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

/// [chosen] with what there is to show put in. Where this phone has nothing and never had, what
/// another phone of the account sent stays.
Future<({Shown shown, Set<Graph> mine})> _filled(_Record kept, Shown chosen, DateTime now) async {
  final local = await ownGraphs(now, exercise: chosen.data[Graph.lift]?['exercise'] as String? ?? kept.exercise);
  final before = kept.mine;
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

/// Everything this phone keeps of what is shown, for the account signed in. It is one value, written
/// in one go, so that whenever the app is closed it is whole.
class _Record {
  _Record(Online online)
    : this._(switch (online.kept[_key]) {
        final Map<dynamic, dynamic> json => jsonDecode(jsonEncode(json)) as Data,
        _ => <String, dynamic>{},
      });
  _Record._(this.json);

  static const _key = 'see';
  final Data json;

  Future<void> save(Online online, SignIn by) => online.keep(by, _key, json);

  /// The service's last answer and nothing else; null before the first.
  Shown? get answer => json['answer'] == null ? null : Shown.fromJson(json['answer'] as Data);
  set answer(Shown? value) => json['answer'] = value?.toJson();

  /// What was chosen and is not known to have arrived, at most one for each part and for `may_name`:
  /// `{'for': …}`, for the exercise also `{'exercise': …}`, and `{'on': …}`. All of them were made
  /// on [answer]: an answer they no longer fit drops them.
  Data get wants => (json['wants'] ??= <String, dynamic>{}) as Data;

  /// What was sent since [answer], to know the service's state by where the answer to it was lost.
  List<dynamic> get sent => (json['sent'] ??= <dynamic>[]) as List<dynamic>;

  /// The answer to "Show the training on this phone on your profile?"
  bool get agreed => json['agreed'] == true;

  String? get exercise => json['exercise'] as String?;

  /// The graphs whose numbers on the service came from this phone's history.
  Set<Graph> get mine => {for (final name in (json['mine'] as List?) ?? const []) Graph.values.byName(name as String)};
  set mine(Set<Graph> value) => json['mine'] = [for (final g in value) g.name];

  /// Whether this want only takes from what is shown: it needs no asking first and always counts.
  bool takes(String part) {
    final want = wants[part] as Map;
    if (part == 'may_name') return want['on'] == false;
    final wanted = Audience.values.byName(want['for'] as String);
    return wanted == Audience.nobody || wanted.index < (answer?.of(Graph.values.byName(part)).index ?? 0);
  }

  /// [answer] with what waits laid over it: what the page shows.
  Shown? get page {
    var shown = answer;
    if (shown == null) return null;
    for (final g in Graph.values) {
      final want = wants[g.name] as Map?;
      if (want == null) continue;
      shown = shown!.withAudience(g, Audience.values.byName(want['for'] as String));
      // Another exercise: the numbers there are those of the one before.
      final other = want['exercise'];
      if (other != null && other != shown.data[g]?['exercise']) shown = shown.copy(data: {...shown.data}..remove(g));
    }
    if (wants['may_name'] case final Map<dynamic, dynamic> want) shown = shown!.copy(mayName: want['on'] as bool);
    return shown!.copy(data: {...shown.data}..removeWhere((g, _) => shown!.of(g) == Audience.nobody));
  }

  /// Whether [state] has what [part] wants.
  bool _met(String part, Shown state) {
    final want = wants[part] as Map;
    if (part == 'may_name') return state.mayName == want['on'];
    final g = Graph.values.byName(part);
    final exercise = want['exercise'];
    return state.of(g).name == want['for'] && (exercise == null || state.data[g]?['exercise'] == exercise);
  }

  /// Whether [state] is what was last answered, or that with what this phone has sent since.
  bool _ours(Shown state) {
    final last = answer;
    if (last == null || state.n == last.n) return true;
    // One step at most: a sending that failed may never have arrived, so a number further on can as
    // well be another phone's, though everything looks as this one would have left it.
    if (state.n != last.n + 1) return false;
    var states = <Shown>[last];
    for (final body in sent) {
      states = [...states, for (final one in states) _with(one, body as Data)];
    }
    return states.skip(1).any(state.sameAs);
  }

  bool _fewer(String part, Shown state) {
    final last = answer!;
    if (part == 'may_name') return last.mayName && !state.mayName;
    final g = Graph.values.byName(part);
    return state.of(g).index < last.of(g).index;
  }

  /// Takes [state] as the service's. [answered] are the wants of the request it answers: they are
  /// done with, unless changed while it was under way. What gives and no longer fits is dropped, and
  /// [dropped] says so. [noNumbers] is that the request only took away, so carried no numbers.
  void hear(Shown state, DateTime now, {Data answered = const {}, bool noNumbers = false}) {
    final ours = _ours(state);
    for (final part in wants.keys.toList()) {
      final was = answered[part];
      final done = was != null && _plain(was) == _plain(wants[part]);
      final met = _met(part, state);
      // What takes away is kept until its own answer: it counts, whatever was said elsewhere.
      if (!done && takes(part)) continue;
      // The exercise picked went without its numbers: it is still to go, as long as as many may see it
      // as was chosen.
      final want = wants[part] as Map;
      if (done && noNumbers && !met && want['exercise'] != null && state.of(Graph.lift).name == want['for']) continue;
      // Seen by fewer than in the last answer: someone has taken it back since.
      if (!met && (!ours || !takes(part) && _fewer(part, state))) {
        dropped('', now);
        wants.remove(part);
      } else if (done || met) {
        wants.remove(part);
      }
    }
    answer = state;
    json.remove('sent');
    // The exercise of what is shown stays the chosen one, unless another is on its way.
    final shown = state.data[Graph.lift]?['exercise'];
    if (shown != null && wants['lift'] == null) json['exercise'] = shown;
  }

  /// Something chosen here will not be: [why] is empty where it was changed elsewhere. Nothing new is
  /// sent by itself until the week is over.
  void dropped(String why, DateTime now) {
    json['dropped'] = why;
    if (why.isEmpty) json['elsewhere'] = true;
    json['held'] = dateText(weekStart(now));
  }
}

/// Of [see], the record as kept: the answer and the choices that only take away. They outlive a
/// sign-in that the service ends. Null where nothing of that kind waits.
Data? takingAway(Object? see) {
  if (see is! Map) return null;
  final record = _Record._(jsonDecode(jsonEncode(see)) as Data);
  record.wants.removeWhere((part, _) => !record.takes(part));
  // Which exercise is shown is not a taking away.
  (record.wants['lift'] as Map?)?.remove('exercise');
  return record.wants.isEmpty ? null : {'answer': record.json['answer'], 'wants': record.wants};
}

/// What the page shows of what is chosen: the service's last answer with what waits laid over it.
Shown? cachedShown(Online online) => _Record(online).page;

/// The exercise chosen on this phone, also while nobody sees it.
String? chosenExercise(Online online) => _Record(online).exercise;

/// Null, or why something chosen on this phone was not saved: empty where it was changed elsewhere.
String? shownDropped(Online online) => _Record(online).json['dropped'] as String?;

Future<void> forgetDropped(Online online) async {
  if (online.current case final by?) {
    final kept = _Record(online)
      ..json.remove('dropped')
      ..json.remove('elsewhere');
    await kept.save(online, by);
  }
}

/// Whether the person has yet to say that the training on this phone may be shown: something is
/// shown already, chosen before this sign-in, and the phone may hold someone else's training, or a
/// little of one's own.
bool mustAgree(Online online) {
  final kept = _Record(online);
  return (kept.answer?.any ?? false) && !kept.agreed;
}

/// The answer to "Show the training on this phone on your profile?", kept until signing out.
Future<void> agreeToShow(Online online, bool yes) async {
  if (online.current case final by?) {
    final kept = _Record(online)
      ..json['agreed'] = yes
      ..json.remove('asked')
      ..json.remove('held');
    await kept.save(online, by);
  }
}

/// The parts that wait to be sent: those that only take away, and those that give.
({Set<String> less, Set<String> more}) waitingShown(Online online) {
  final kept = _Record(online);
  final less = kept.wants.keys.where(kept.takes).toSet();
  return (less: less, more: kept.wants.keys.toSet().difference(less));
}

/// Takes back what waits to give. What takes away cannot be taken back.
Future<void> forgetShown(Online online) async {
  final by = online.current;
  if (by == null) return;
  final kept = _Record(online);
  final more = waitingShown(online).more;
  kept.wants.removeWhere((part, _) => more.contains(part));
  await kept.save(online, by);
  online.changed();
}

/// Sending and refreshing take turns: one that read before the other sent would send what was before.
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

/// Asks what is stored, and takes it over.
Future<Shown> _ask(Online online, SignIn by) async {
  final state = Shown.fromJson(await online.act(by, 'GET', shownPath));
  final kept = _Record(online)..hear(state, online.now());
  await kept.save(online, by);
  return state;
}

/// One sending: noted first, so that it is known again if the answer is lost.
Future<void> _put(Online online, SignIn by, Data body, Data answered, {bool noNumbers = false}) async {
  final before = _Record(online);
  Data bare(Object? one) => {...one as Data}..remove('n');
  if (!before.sent.any((one) => _plain(bare(one)) == _plain(bare(body)))) {
    before.sent.add(body);
    // The last few are enough.
    if (before.sent.length > 4) before.sent.removeAt(0);
  }
  await before.save(online, by);
  final state = Shown.fromJson(await online.act(by, 'PUT', shownPath, body: body));
  final kept = _Record(online)..hear(state, online.now(), answered: answered, noNumbers: noNumbers);
  await kept.save(online, by);
}

/// Sends what waits, looking at the record and nothing else. Returns why something still waits, or
/// null. What the service refuses is dropped, and said by [Online.shownRefused].
Future<Problem?> sendShown(Online online) => _inTurn(online, () async {
  final by = online.current;
  if (by == null) return null;
  while (identical(by, online.current)) {
    var kept = _Record(online);
    if (kept.wants.isEmpty) return null;
    var answered = <String, dynamic>{
      for (final part in kept.wants.keys)
        if (kept.takes(part)) part: {...kept.wants[part] as Map},
    };
    try {
      if (answered.isNotEmpty) {
        // What takes away goes first and alone, without asking: nothing can stand in its way.
        await _put(
          online,
          by,
          {
            'n': kept.answer!.n + 1,
            for (final MapEntry(:key, :value) in answered.entries)
              key: key == 'may_name' ? false : {'for': (value as Map)['for']},
          },
          answered,
          noNumbers: true,
        );
      } else {
        final state = await _ask(online, by);
        kept = _Record(online);
        // What takes away may have come in while asking: it goes first, and alone.
        if (kept.wants.isEmpty || kept.wants.keys.any(kept.takes)) continue;
        answered = {
          for (final part in kept.wants.keys) part: {...kept.wants[part] as Map},
        };
        final filled = await _filled(kept, kept.page!, online.now());
        final full = filled.shown.toJson();
        kept = _Record(online);
        kept.mine = {
          ...kept.mine.where((g) => !answered.containsKey(g.name)),
          ...filled.mine.where((g) => answered.containsKey(g.name)),
        };
        await kept.save(online, by);
        await _put(online, by, {'n': state.n + 1, for (final part in answered.keys) part: full[part]}, answered);
      }
    } on Problem catch (p) {
      if (!identical(by, online.current)) return null;
      if (p.waits) return p;
      // Refused: not sent again, and the page goes back to what there is.
      final after = _Record(online);
      after.wants.removeWhere((part, want) => answered.isEmpty || _plain(answered[part]) == _plain(want));
      after.json.remove('sent');
      after.dropped(p.sentence, online.now());
      await after.save(online, by);
      online.shownRefused = p;
      online.changed();
    }
  }
  return null;
});

/// What is chosen as this phone knows it: from the service, or what was last kept where it cannot be
/// asked. Null when neither is there.
Future<Shown?> loadShown(Online online) => _inTurn(online, () async {
  final mine = online.hold();
  if (mine == null) return null;
  try {
    await _ask(online, mine.by);
  } on Problem catch (p) {
    // A service that does not know this yet: nothing of it is saved.
    if (p.code == 'not_found') {
      await online.keep(mine.by, _Record._key, null);
      rethrow;
    }
  }
  return mine.still() ? cachedShown(online) : null;
});

/// Keeps what was chosen and sends it, or leaves it waiting. Throws the [Problem] the service gave,
/// and one named `offline` when nothing is known of what is shown and it cannot be asked.
Future<Sent> chooseShown(Online online, Shown Function(Shown) change, DateTime now) async {
  final mine = online.hold();
  if (mine == null) throw Problem('signed_out');
  try {
    await loadShown(online);
  } on Problem catch (p) {
    // Where the service cannot just now, what was last heard is chosen from.
    if (!p.waits) rethrow;
  }
  if (!mine.still()) throw Problem('signed_out');
  final kept = _Record(online);
  final page = kept.page;
  // Nothing is chosen on a phone that does not know what is shown.
  if (page == null) throw Problem('offline');
  final next = change(page);
  final picked = next.data[Graph.lift]?['exercise'] != page.data[Graph.lift]?['exercise'];
  // Whether more of one's training is asked to be shown, or other training.
  final gives =
      Graph.values.any((g) => next.of(g).index > page.of(g).index) || picked && next.of(Graph.lift) != Audience.nobody;
  if (gives) {
    if (mustAgree(online)) throw Problem('ask_first');
    kept.json['agreed'] = true;
  }
  for (final g in Graph.values) {
    if (next.of(g) == page.of(g)) continue;
    // A change of who sees it keeps the exercise that was picked and is not there yet.
    String? other;
    if (g == Graph.lift && next.of(g) != Audience.nobody) {
      final there = kept.answer?.data[g]?['exercise'];
      other =
          (kept.wants[g.name] as Map?)?['exercise'] as String? ??
          (there != null && kept.exercise != there ? kept.exercise : null);
    }
    kept.wants[g.name] = {'for': next.of(g).name, 'exercise': ?other};
  }
  if (picked) {
    final exercise = next.data[Graph.lift]?['exercise'] as String?;
    kept.json['exercise'] = exercise;
    if (next.of(Graph.lift) != Audience.nobody) {
      kept.wants['lift'] = {'for': next.of(Graph.lift).name, 'exercise': exercise};
    }
  }
  if (next.mayName != page.mayName) kept.wants['may_name'] = {'on': next.mayName};
  // What is shown more narrowly is without its numbers until they are sent anew.
  if (kept.wants.keys.any(
    (part) => kept.takes(part) && part != 'may_name' && next.of(Graph.values.byName(part)) != Audience.nobody,
  )) {
    kept.json.remove('asked');
  }
  kept.json.remove('held');
  final chosen = [for (final part in kept.wants.keys) part];
  await kept.save(online, mine.by);
  if (chosen.isEmpty) return Sent.now;
  online.shownRefused = null;
  await online.flush();
  if (!mine.still()) throw Problem('signed_out');
  if (online.shownRefused case final refused?) {
    // Said now, to the one who chose. What was changed elsewhere is still to be said.
    final kept = _Record(online);
    kept.json['elsewhere'] == true ? kept.json['dropped'] = '' : kept.json.remove('dropped');
    await kept.save(online, mine.by);
    throw refused;
  }
  final after = _Record(online);
  if (after.wants.isNotEmpty) return Sent.later;
  if (after.json['asked'] == null && (after.answer?.any ?? false)) await refreshShown(online, now);
  return Sent.now;
}

/// Sends anew what is shown if it has changed: once a week has ended for the year and the exercise,
/// as it happens for the week. Asks the service nothing while nobody is shown anything, but once a
/// week, since another phone may have chosen. Never throws.
Future<void> refreshShown(Online online, DateTime now) async {
  if (online.current == null || !online.adult) return;
  // What waits goes first.
  if (_Record(online).wants.isNotEmpty) await online.flush();
  await _inTurn(online, () => _refresh(online, now));
}

Future<void> _refresh(Online online, DateTime now) async {
  final mine = online.hold();
  if (mine == null) return;
  try {
    final monday = dateText(weekStart(now));
    var kept = _Record(online);
    // Held for the week in which it was answered otherwise.
    if (kept.wants.isNotEmpty || kept.json['held'] == monday) return;
    final cached = kept.answer;
    if (kept.json['asked'] == monday) {
      if (cached == null || !cached.any || !kept.agreed) return;
      if ((await _filled(kept, cached, now)).shown.sameAs(cached)) return;
    }
    final server = await _ask(online, mine.by);
    kept = _Record(online);
    // What is there stays as it is, until the person agrees.
    if (kept.agreed || !server.any) {
      final filled = await _filled(kept, server, now);
      if (!mine.still()) return;
      kept = _Record(online)..mine = filled.mine;
      await kept.save(online, mine.by);
      if (server.any && !filled.shown.sameAs(server)) {
        final full = filled.shown.toJson();
        await _put(online, mine.by, {
          'n': server.n + 1,
          for (final g in Graph.values)
            if (server.of(g) != Audience.nobody) g.name: full[g.name],
        }, const {});
      }
    }
    await (_Record(online)..json['asked'] = monday).save(online, mine.by);
  } on Problem {
    // Tried again the next time.
  }
}

/// [stored] with the parts that [body] has in their place; a part it has not stays.
Shown _with(Shown stored, Data body) => Shown.fromJson({...stored.toJson(), ...body});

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
