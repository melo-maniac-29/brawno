import 'dart:math';

import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/library/how.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/online/api.dart' show Published;
import 'package:fit_app/online/plan_parts.dart';
import 'package:fit_app/plans/choose_page.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/team/entry.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/files.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/week/day_sheet.dart';
import 'package:fit_app/week/week.dart';
import 'package:fit_app/workout/open_workout.dart';
import 'package:fit_app/workout/routine_draft.dart';
import 'package:fit_app/workout/sections.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Said on every plan's page, whoever made it.
const safetyLine =
    'Stop if something hurts, or if you feel chest pain, feel faint or cannot catch your breath. '
    'Ask a doctor first if you have a health problem.';

/// A plan shown at the first start.
class PlanOffer {
  const PlanOffer(this.card, {required this.place, required this.start, this.why, this.fromOthers = false});
  final PlanCard card;

  /// Where the person said they train.
  final Place place;

  /// What they said about having lifted.
  final Start start;

  /// Why this one, in place of the plan's first sentence.
  final String? why;

  /// Opened from the other plans, which are one step back.
  final bool fromOthers;
}

/// The sentences of what a plan says about itself.
List<String> sentences(String about) => about.trim().isEmpty ? const [] : about.trim().split(RegExp(r'(?<=[.!?])\s+'));

/// A title whose "3 days" and "30 min" do not come apart.
String held(String title) => title.replaceAll(RegExp(r'(?<=\d) (?=(days|min)\b)'), '\u00a0');

/// Names that keep their capital in the middle of a line.
final _named = RegExp(r'^(Arnold|Bulgarian|Cossack|Cuban|Pallof|Romanian|T-bar|Zottman)\b');

/// "Leg press, chest press, lat pulldown and 4 more".
String firstExercises(Iterable<String> names) {
  final all = names.toList();
  final shown = [
    for (final (i, name) in all.take(3).indexed)
      // Only a word written as a word gets a small letter: not "DB press".
      i > 0 && !_named.hasMatch(name) && RegExp(r'^[A-Z][a-z]').hasMatch(name)
          ? name[0].toLowerCase() + name.substring(1)
          : name,
  ].join(', ');
  return all.length > 3 ? '$shown and ${all.length - 3} more' : shown;
}

/// The line with a small first letter, unless it begins with a name.
String _midway(String line) =>
    _named.hasMatch(line) || !RegExp(r'^[A-Z][a-z]').hasMatch(line) ? line : line[0].toLowerCase() + line.substring(1);

/// What an open day says of an exercise: "2 × 10 to 12".
String planAmount(Exercise e, RoutineExercise entry) =>
    workSummary(e, entry).replaceFirst(RegExp(r' sets? of '), ' × ');

/// A plan that could not be loaded.
class PlanFailed extends StatelessWidget {
  const PlanFailed(this.again, {super.key});
  final VoidCallback again;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PageHead(),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              children: [Headline('That did not load', AppType.question, header: true)],
            ),
          ),
          Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 12), child: BigButton('Try again', again)),
        ],
      ),
    ),
  );
}

/// A row leading to another plan.
class PlanLink extends StatelessWidget {
  const PlanLink({
    super.key,
    required this.title,
    required this.under,
    required this.onTap,
    this.minHeight = 64,
    this.value,
  });
  final String title, under;

  /// At the right: how long it takes.
  final String? value;
  final VoidCallback onTap;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final big = isBigText(context);
    final end = value == null ? null : Text(value!, style: AppType.small.copyWith(color: c.dim));
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 24),
            constraints: BoxConstraints(minHeight: minHeight),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.line)),
            ),
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              spacing: 12,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: AppType.list),
                      // Large words are never cut off.
                      if (under.isNotEmpty)
                        Text(
                          under,
                          maxLines: big ? null : 2,
                          overflow: big ? null : TextOverflow.ellipsis,
                          style: AppType.small.copyWith(color: c.dim),
                        ),
                      if (big) ?end,
                    ],
                  ),
                ),
                if (!big) ?end,
                Glyph(Glyphs.forward, size: 16, color: c.dim),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

typedef _Data = ({Map<String, Exercise> exercises, (PlanCard, Plan)? gentle, (PlanCard, Plan)? shorter, bool yours});

/// What is in a plan, before it is used.
class PlanPage extends StatefulWidget {
  const PlanPage(this.plan, {super.key, this.keepBelow = false, this.published, this.offer});
  final Plan plan;

  /// What the service says of it, when it is a published one.
  final Published? published;

  /// Return to what was being done after using it, instead of going to the Today tab.
  final bool keepBelow;

  /// Set at the first start.
  final PlanOffer? offer;

  @override
  State<PlanPage> createState() => _PlanPageState();
}

class _PlanPageState extends State<PlanPage> {
  /// The day whose exercises are shown; from 7 on, the routines no day uses.
  late int _open = max(0, _plan.week.indexWhere((slot) => slot != null));
  var _busy = false;

  Plan get _plan => widget.plan;

  Future<_Data> _load() async {
    final exercises = await exercisesById([
      for (final r in _plan.routines)
        for (final e in r.exercises) e.exerciseId,
    ]);
    (PlanCard, Plan)? gentle;
    if (widget.offer case final offer? when offer.card.id != gentleFile) {
      final card = await offeredWeek(offer.place, 3, Start.gently);
      gentle = (card, await card.open());
    }
    final yours = !isOneDay(_plan) && widget.offer == null && await _isYourWeek();
    (PlanCard, Plan)? shorter;
    if (widget.offer case final offer?) {
      final card = await shorterWeek(offer.place, offer.card, offer.start);
      if (card != null) shorter = (card, await card.open());
    }
    return (exercises: exercises, gentle: gentle, shorter: shorter, yours: yours);
  }

  /// Runs one thing at a time, so a double tap does not do it twice.
  Future<void> _once(Future<void> Function() job) async {
    if (_busy) return;
    _busy = true;
    try {
      await job();
    } finally {
      _busy = false;
    }
  }

  Future<void> _share() =>
      attempt(context, () async => shareFile(fileName(_plan.title), await store.writePlan(plan: _plan)));

  Future<void> _useWeek() => _once(() async {
    await takeWeek(
      context,
      name: _plan.title,
      next: [for (final i in _plan.week) i == null ? null : _plan.routines[i].name],
      use: () => store.usePlanWeek(
        name: _plan.title,
        routines: _plan.routines,
        days: _plan.week,
        week: weekDates(today()),
        todayDate: dateText(today()),
      ),
      later: _saveWeek,
      keepBelow: widget.keepBelow,
      // At the first start Today says it all.
      quiet: widget.offer != null,
    );
  });

  /// Whether the week in use has this plan's workouts on this plan's days.
  Future<bool> _isYourWeek() async {
    final week = await activeWeek();
    if (week == null) return false;
    final routines = (await loadRoutines()).byId;
    return _plan.week.indexed.every((day) {
      final (i, slot) = day;
      return _sameWorkout(slot == null ? null : _plan.routines[slot], routines[week.days[i]]);
    });
  }

  /// Weights are not part of a plan: those put in since are the person's own.
  static bool _sameWorkout(Routine? planned, Routine? mine) {
    if (planned == null || mine == null) return planned == mine;
    List<Object?> parts(Routine r) => [
      r.name.trim(),
      for (final e in r.exercises) ...[
        e.exerciseId,
        e.section,
        e.notes,
        ...e.alternatives,
        for (final s in e.sets) (s.setType, s.target.reps, s.repsMax, s.target.durationS, s.target.distanceM, s.restS),
      ],
    ];
    return listEquals(parts(planned), parts(mine));
  }

  /// Kept for later, without taking the place of the one in use.
  Future<void> _saveWeek() async {
    final messenger = ScaffoldMessenger.of(context);
    Future<void> save() => store.savePlanWeek(name: _plan.title, routines: _plan.routines, days: _plan.week);
    if (!await attempt(context, save)) return;
    dataChanged.value++;
    showNote(messenger, 'Saved for later, in Plans.');
  }

  /// The one-day workout among the person's own routines.
  Future<int> _keep() => store.keepRoutine(routine: _plan.routines.single);

  Future<void> _start() => _once(() async {
    var id = 0;
    if (!await attempt(context, () async => id = await _keep()) || !mounted) return;
    final navigator = Navigator.of(context);
    await openWorkout(context, routineId: id, onRunning: widget.keepBelow ? null : () => goHome(navigator));
  });

  Future<void> _save() => _once(() async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await attempt(context, _keep)) return;
    dataChanged.value++;
    showNote(messenger, 'Saved. It is in Plans, under Your workouts.');
  });

  Future<void> _putOnDay() => _once(() async {
    final now = today();
    final days = daysFrom(now, 7);
    final chosen = await chooseOption<DateTime>(
      context,
      title: 'Put on a day',
      about: 'Only that date changes.',
      options: [
        for (final (i, day) in days.indexed)
          (day, Glyphs.today, i == 0 ? 'Today' : weekdayNames[day.weekday - 1], null),
      ],
    );
    if (chosen == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    if (!await attempt(context, () async => store.setDate(date: dateText(chosen), routineId: await _keep()))) return;
    showNote(messenger, '${_plan.title} is on ${weekdayNames[chosen.weekday - 1]}.');
    if (!widget.keepBelow) return goHome(navigator);
    dataChanged.value++;
    navigator.pop();
  });

  Future<void> _others() async {
    if (!ModalRoute.of(context)!.isCurrent) return;
    final offer = widget.offer!;
    if (offer.fromOthers) return Navigator.pop(context);
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => OtherPlansPage(place: offer.place, start: offer.start, shown: offer.card),
      ),
    );
  }

  Future<void> _gentle(PlanCard card, Plan plan) async {
    if (!ModalRoute.of(context)!.isCurrent) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        // Whoever taps the row under another plan wants to go gently.
        builder: (_) => PlanPage(
          plan,
          offer: PlanOffer(card, place: widget.offer!.place, start: Start.gently),
        ),
      ),
    );
  }

  Future<void> _shorter(PlanCard card, Plan plan) async {
    if (!ModalRoute.of(context)!.isCurrent) return;
    final offer = widget.offer!;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => PlanPage(
          plan,
          offer: PlanOffer(card, place: offer.place, start: offer.start),
        ),
      ),
    );
  }

  Widget _head(BuildContext context) => PageHead(
    action: switch (widget.published) {
      final published? => publishedActions(context, published),
      null => widget.offer == null ? QuietAction('Send it', _share) : null,
    },
  );

  @override
  Widget build(BuildContext context) => Material(
    // The tap that brought this page was about here; a double tap must not press a button.
    child: Settle(
      child: Loader(
        load: _load,
        header: SafeArea(child: _head(context)),
        failed: (message, again) => PlanFailed(again),
        builder: (context, data) => Scaffold(
          body: _offered
              // The way back scrolls away with the page.
              ? SafeArea(bottom: false, child: _body(context, data))
              : SafeArea(
                  bottom: false,
                  child: Column(
                    children: [
                      _head(context),
                      Expanded(child: _body(context, data)),
                    ],
                  ),
                ),
          bottomNavigationBar: SafeArea(child: _foot(context, data)),
        ),
      ),
    ),
  );

  Widget _foot(BuildContext context, _Data data) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: isOneDay(_plan)
          ? [
              BigButton('Start', _start),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Wrap(
                  spacing: 32,
                  children: [
                    QuietAction('Put on a day', _putOnDay),
                    QuietAction('Save', _save),
                    TeamEntry(quiet: true, label: 'Train together', routine: (name: _plan.title, save: _keep)),
                  ],
                ),
              ),
            ]
          : [
              if (data.yours)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text('This is your plan.', textAlign: TextAlign.center, style: AppType.text),
                )
              else
                BigButton('Use this plan', _useWeek),
              if (widget.offer != null)
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 32,
                  children: [
                    if (data.shorter case (final card, final plan))
                      QuietAction('Shorter days', () => _shorter(card, plan), centred: true),
                    QuietAction('See other plans', _others, centred: true),
                  ],
                ),
            ],
    ),
  );

  /// The first plan offered is shown as the week to come.
  bool get _offered => widget.offer != null && !widget.offer!.fromOthers;

  Widget _body(BuildContext context, _Data data) {
    final c = context.colors;
    final published = widget.published;
    final about = sentences(_plan.about);
    final dim = AppType.text.copyWith(color: c.dim);
    final single = isOneDay(_plan);
    Widget across(Widget child, {double top = 0}) =>
        Padding(padding: EdgeInsets.fromLTRB(24, top, 24, 0), child: child);
    // Where it is done, unless the words above say so already.
    bool said(String words, String pattern) => RegExp(pattern, caseSensitive: false).hasMatch(words);
    final at = switch (_plan.place) {
      Place.gym => said('${_plan.title} ${widget.offer?.why ?? ''}', 'gym') ? null : 'at the gym',
      _ => said(_plan.title, 'home|dumbbell|equipment') ? null : 'at home',
    };
    final minutes = planMinutes(_plan.routines, data.exercises);
    final long = minutes > 0 && !(single && _plan.title.contains(' min'))
        ? ['About $minutes min${single ? '' : ' a day'}', ?at].join(', ')
        : at == null
        ? null
        : '${at[0].toUpperCase()}${at.substring(1)}';
    final rest = about.skip(1).toList();
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        if (_offered) ...[
          _head(context),
          across(Headline('Here is your week.', AppType.question, header: true), top: 8),
          // One line under the heading says which week it is and how long a day takes.
          across(Text(held('${_plan.title}. ${long == null ? '' : '$long.'}'), style: dim), top: 8),
        ] else
          across(Headline(_plan.title, AppType.question, header: true)),
        if (published != null)
          across(Align(alignment: Alignment.centerLeft, child: publishedBy(context, published)))
        else if (_plan.author.isNotEmpty && _plan.author != 'Brawno')
          across(Text('By ${_plan.author}', style: dim), top: 12),
        if (widget.offer?.why case final why?)
          across(Text(why, style: AppType.text), top: 12)
        else if (!_offered && about.isNotEmpty)
          across(Text(about.first), top: 12),
        if (!_offered && long != null) across(Text(long, style: dim), top: 4),
        if (published != null) PublishedAbout(published),
        const SizedBox(height: 24),
        if (single)
          ..._exercises(context, _plan.routines.single, data.exercises)
        else ...[
          for (final (day, slot) in _plan.week.indexed)
            if (slot != null) _day(context, day, weekdayNames[day], _plan.routines[slot], data.exercises),
          ..._unused(context, data.exercises),
          Divider(height: 1, thickness: 1, indent: 24, endIndent: 24, color: c.line),
          ..._shown(context, data.exercises),
        ],
        if (data.gentle case (final card, final plan)) ...[
          const SizedBox(height: 16),
          PlanLink(title: 'Want it gentler?', under: '${card.title}, at home', onTap: () => _gentle(card, plan)),
        ],
        across(Text(safetyLine, style: AppType.small.copyWith(color: c.dim)), top: 16),
        if (rest.isNotEmpty) ...[
          const SectionTitle('How to train'),
          for (final (i, line) in rest.indexed)
            across(
              MergeSemantics(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 16,
                  children: [
                    Text('${i + 1}', style: dim),
                    Expanded(child: Text(line, style: AppType.text)),
                  ],
                ),
              ),
              top: 8,
            ),
        ],
        const SizedBox(height: 24),
      ],
    );
  }

  /// One day: its name and length. A tap shows its exercises under the days.
  Widget _day(BuildContext context, int key, String? weekday, Routine routine, Map<String, Exercise> exercises) {
    final c = context.colors;
    final chosen = _open == key;
    final big = isBigText(context);
    final grown = min(MediaQuery.textScalerOf(context).scale(10) / 10, 1.6);
    final line = firstExercises([
      for (final e in mainPart(routine))
        if (exercises[e.exerciseId] case final exercise?) listName(exercise),
    ]);
    void choose() => setState(() => _open = key);
    final length = '${routineMinutes(routine, exercises)} min';
    final dim = AppType.small.copyWith(color: c.dim);
    final day = weekday == null ? null : Text(weekday.substring(0, 3), style: dim);
    final name = Text(routine.name, style: chosen ? AppType.weight(600, 17) : AppType.list);
    return Semantics(
      container: true,
      button: true,
      selected: chosen,
      // In the middle of the sentence the first exercise has a small letter too.
      label: [?weekday, routine.name, if (line.isNotEmpty) _midway(line), length].join(', '),
      onTap: choose,
      excludeSemantics: true,
      child: InkWell(
        onTap: choose,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 24),
          constraints: const BoxConstraints(minHeight: 56),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: c.line)),
          ),
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: big
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ?day,
                    name,
                    Text(length, style: dim),
                  ],
                )
              : Row(
                  children: [
                    if (day != null) SizedBox(width: 56 * grown, child: day),
                    Expanded(child: name),
                    Text(length, style: dim),
                  ],
                ),
        ),
      ),
    );
  }

  /// What is done on the day chosen.
  List<Widget> _shown(BuildContext context, Map<String, Exercise> exercises) {
    final (String, Routine)? shown = switch (_open) {
      < 7 when _plan.week[_open] != null => ('On ${weekdayNames[_open]}', _plan.routines[_plan.week[_open]!]),
      >= 7 => ('In ${_plan.routines[_open - 7].name}', _plan.routines[_open - 7]),
      _ => null,
    };
    if (shown case (final on, final routine)) {
      return [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 4),
          child: Semantics(
            header: true,
            child: Text(on, style: AppType.small.copyWith(color: context.colors.dim)),
          ),
        ),
        ..._exercises(context, routine, exercises),
      ];
    }
    return const [];
  }

  /// The routines no day of the week uses. They are saved and shared with the rest.
  List<Widget> _unused(BuildContext context, Map<String, Exercise> exercises) {
    final unused = [
      for (final (i, routine) in _plan.routines.indexed)
        if (!_plan.week.contains(i)) (i, routine),
    ];
    return [
      if (unused.isNotEmpty) const SectionTitle('Also in this plan'),
      for (final (i, routine) in unused) _day(context, 7 + i, null, routine, exercises),
    ];
  }

  List<Widget> _exercises(BuildContext context, Routine routine, Map<String, Exercise> exercises) =>
      inSections(routine.exercises, (e) => e.section, (entry) {
        final e = exercises[entry.exerciseId];
        if (e == null) return null;
        final name = Text(e.name, style: AppType.text);
        final amount = Text(
          workSummary(e, entry),
          textAlign: isBigText(context) ? TextAlign.start : TextAlign.end,
          style: AppType.small.copyWith(color: context.colors.dim),
        );
        return MergeSemantics(
          child: Semantics(
            button: true,
            child: InkWell(
              onTap: () => openExercise(context, e.id),
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
                alignment: Alignment.centerLeft,
                child: isBigText(context)
                    ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [name, amount])
                    : LayoutBuilder(
                        builder: (context, size) => Row(
                          spacing: 12,
                          children: [
                            Expanded(child: name),
                            // "30 s, each side" takes a second line before the name loses half.
                            ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: size.maxWidth / 2),
                              child: amount,
                            ),
                          ],
                        ),
                      ),
              ),
            ),
          ),
        );
      });
}
