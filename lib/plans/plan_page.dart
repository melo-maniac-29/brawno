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
import 'package:fit_app/ui/scene.dart';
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

/// The small lines under a row's name stand as far apart as the lines above them.
final underRow = AppType.small.copyWith(height: 1.6);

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
    final dim = context.colors.dim;
    final big = isBigText(context);
    final end = value == null ? null : Text(value!, style: AppType.weight(600, 16));
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: BoxConstraints(minHeight: max(minHeight, 78)),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: AppType.weight(600, 19).copyWith(height: 1.2)),
                      // Large words are never cut off.
                      Text(
                        under,
                        maxLines: big ? null : 2,
                        overflow: big ? null : TextOverflow.ellipsis,
                        style: AppType.small.copyWith(color: dim),
                      ),
                      if (big) ?end,
                    ],
                  ),
                ),
                if (!big) ?end,
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Glyph(Glyphs.forward, size: 18, color: dim),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

typedef _Data = ({Map<String, Exercise> exercises, (PlanCard, Plan)? gentle, bool yours});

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
  int? _open;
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
    return (exercises: exercises, gentle: gentle, yours: yours);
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
        for (final (i, day) in days.indexed) (day, Icons.event, i == 0 ? 'Today' : weekdayNames[day.weekday - 1], null),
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
              // The sky runs behind the status bar and scrolls away with the page.
              ? UnderStatusBar(Skies.day.sky, child: _body(context, data))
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
              if (widget.offer != null) Center(child: QuietAction('See other plans', _others)),
            ],
    ),
  );

  /// The first plan offered is shown as the week to come, under the sun.
  bool get _offered => widget.offer != null && !widget.offer!.fromOthers;

  Widget _sky(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    // A small or large-worded screen needs the room for the week, not for the sun.
    final space = isBigText(context) || screen.height < 700 ? null : 120.0;
    // The day's colours in both themes, on the page's own ground.
    return Theme(
      data: Theme.of(context).copyWith(brightness: Brightness.light),
      child: Scene(
        Time.day,
        space: space,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _head(context),
            SizedBox(height: space == null ? 0 : space - 56),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Headline('Here is\nyour week.', AppType.question, header: true),
            ),
            SizedBox(height: space == null ? 56 : 96),
          ],
        ),
      ),
    );
  }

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
    final rest = about.skip(1).join(' ');
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        if (_offered) ...[
          _sky(context),
          across(Headline(_plan.title, AppType.next, header: true)),
        ] else
          across(Headline(_plan.title, AppType.question, header: true)),
        if (published != null)
          across(Align(alignment: Alignment.centerLeft, child: publishedBy(context, published)))
        else if (_plan.author.isNotEmpty && _plan.author != 'Brawno')
          across(Text('By ${_plan.author}', style: dim), top: 14),
        if (widget.offer?.why case final why?)
          across(Text(why, style: AppType.text.copyWith(fontSize: 18)), top: 14)
        else if (about.isNotEmpty)
          across(Text(about.first), top: 14),
        if (minutes > 0 && !(single && _plan.title.contains(' min')))
          across(Text(['About $minutes min${single ? '' : ' a day'}', ?at].join(', '), style: dim))
        else if (at != null)
          across(Text('${at[0].toUpperCase()}${at.substring(1)}', style: dim)),
        if (published != null) PublishedAbout(published),
        const SizedBox(height: 14),
        if (single)
          ..._exercises(context, _plan.routines.single, data.exercises)
        else ...[
          for (final (day, slot) in _plan.week.indexed)
            if (slot != null) _day(context, day, weekdayNames[day], _plan.routines[slot], data.exercises),
          ..._unused(context, data.exercises),
        ],
        if (data.gentle case (final card, final plan)) ...[
          const SizedBox(height: 8),
          PlanLink(title: 'Want it gentler?', under: '${card.title}, at home', onTap: () => _gentle(card, plan)),
        ],
        across(Text(safetyLine, style: AppType.small.copyWith(color: c.dim)), top: 12),
        if (rest.isNotEmpty) ...[const SectionTitle('How to train'), across(Text(rest))],
        const SizedBox(height: 20),
      ],
    );
  }

  /// One day: its name and first exercises, and on a tap all of them, in place.
  Widget _day(BuildContext context, int key, String? weekday, Routine routine, Map<String, Exercise> exercises) {
    final c = context.colors;
    final open = _open == key;
    final big = isBigText(context);
    final grown = min(MediaQuery.textScalerOf(context).scale(10) / 10, 1.6);
    final names = [
      for (final e in mainPart(routine))
        if (exercises[e.exerciseId] case final exercise?) listName(exercise),
    ];
    final line = firstExercises(names);
    void toggle() => setState(() => _open = open ? null : key);
    final length = '${routineMinutes(routine, exercises)} min';
    final day = weekday == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Text(weekday.substring(0, 3), style: AppType.weight(600, 16)),
          );
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(routine.name, style: AppType.weight(600, 19).copyWith(height: 1.2)),
        if (!open) Text(line, style: AppType.small.copyWith(color: c.dim)),
        if (big) Text(length, style: AppType.weight(600, 16)),
      ],
    );
    final arrow = Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Transform.flip(
        flipY: open,
        child: Glyph(Glyphs.down, size: 18, color: c.dim),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          container: true,
          button: true,
          expanded: open,
          // In the middle of the sentence the first exercise has a small letter too.
          label: [?weekday, routine.name, if (line.isNotEmpty) _midway(line), length].join(', '),
          onTap: toggle,
          excludeSemantics: true,
          child: InkWell(
            onTap: toggle,
            child: Container(
              constraints: const BoxConstraints(minHeight: 78),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  if (day != null && !big) SizedBox(width: 44 * grown, child: day),
                  Expanded(
                    child: big && day != null
                        ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [day, words])
                        : words,
                  ),
                  if (!big)
                    Padding(
                      padding: const EdgeInsets.only(top: 1, left: 8),
                      child: Text(length, style: AppType.weight(600, 16)),
                    ),
                  SizedBox(width: 20, child: arrow),
                ],
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: motion(context, 200),
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          child: !open
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: EdgeInsets.only(left: big || weekday == null ? 0 : 48 * grown, bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _exercises(context, routine, exercises),
                  ),
                ),
        ),
      ],
    );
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
        final name = Text(e.name, style: AppType.list);
        final amount = Text(
          planAmount(e, entry),
          textAlign: isBigText(context) ? TextAlign.start : TextAlign.end,
          style: AppType.list.copyWith(color: context.colors.dim),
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
