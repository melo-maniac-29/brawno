/// One client: their seven days, to be changed with the sheets of one's own week, a week to give
/// them, what they have done, and the way to end it.
library;

import 'package:fit_app/app.dart';
import 'package:fit_app/coach/coach.dart';
import 'package:fit_app/coach/source.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/plans/paged_plans.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/plans/wording.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/rows.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/week/day_sheet.dart';
import 'package:fit_app/week/week.dart';
import 'package:fit_app/workout/routine_editor.dart';
import 'package:fit_app/you/past_workout_page.dart';
import 'package:fit_app/you/workout_block.dart';
import 'package:fit_app/you/workouts_page.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show Int64List;
import 'package:material_ui/material_ui.dart';

typedef _Data = ({
  CoachClient client,
  WeekOverview week,
  Map<int, Routine> routines,
  Map<String, Exercise> exercises,
  CoachWaiting waiting,
  List<WorkoutSummary> recent,
  int? grams,
});

class ClientPage extends StatefulWidget {
  const ClientPage(this.relation, this.name, {super.key});
  final String relation, name;

  @override
  State<ClientPage> createState() => _ClientPageState();
}

class _ClientPageState extends State<ClientPage> {
  /// Counts up each time what is held has changed.
  var _held = 0;
  String? _offline;

  /// The one who opened the page: it never shows or changes anything for another.
  final _account = coaching!.online.accountId!;
  late final _source = ClientSource(_account, widget.relation);

  @override
  void initState() {
    super.initState();
    coaching!.addListener(_changed);
    _fetch();
  }

  @override
  void dispose() {
    coaching?.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() => _held++);
  }

  CoachClient? get _client => coaching!.clients.where((c) => c.relation == widget.relation).firstOrNull;

  Future<void> _fetch() async {
    final client = _client;
    if (client == null) return;
    try {
      await coaching!.open(client);
      if (mounted) setState(() => _offline = null);
    } on Problem catch (p) {
      if (mounted) setState(() => _offline = p.sentence);
    }
  }

  Future<_Data?> _load() async {
    final client = _client;
    if (client == null || coaching!.online.accountId != _account) return null;
    final relation = widget.relation;
    final monday = weekStart(today());
    final days = daysFrom(monday, 14);
    final week = await store.viewWeek(
      account: _account,
      relation: relation,
      dayStartsMs: Int64List.fromList([for (final d in days.take(8)) d.millisecondsSinceEpoch]),
      dates: [for (final d in days.take(7)) dateText(d)],
      nextDates: [for (final d in days.skip(7)) dateText(d)],
      today: today().weekday - 1,
    );
    final routines = {for (final r in week.routines) r.id: r};
    final exercises = <String, Exercise>{};
    for (final routine in week.routines) {
      for (final e in routine.exercises) {
        exercises[e.exerciseId] ??= await _source.exercise(e.exerciseId);
      }
    }
    return (
      client: client,
      week: week,
      routines: routines,
      exercises: exercises,
      waiting: await store.bookWaiting(account: _account, relation: relation),
      recent: await _source.workouts(limit: 3),
      grams: await store.bookWeight(account: _account, relation: relation),
    );
  }

  /// Makes a change here, which shows at once and is sent when it can be.
  Future<void> _change(Future<void> Function() change, [String? note]) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await attempt(context, change)) return;
    if (note != null) showNote(messenger, note);
    await coaching!.changed();
  }

  @override
  Widget build(BuildContext context) => SubPage(
    top: PageTop(back: true, title: widget.name),
    child: Loader(
      of: _held,
      load: _load,
      builder: (context, data) => data == null ? const Say('Coaching with them has ended.') : _page(context, data),
    ),
  );

  Widget _page(BuildContext context, _Data data) {
    final (:client, :week, :routines, :exercises, :waiting, :recent, :grams) = data;
    final dim = TextStyle(color: context.colors.dim);
    final now = today();
    Widget words(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
      child: Text(text, style: dim),
    );
    Widget button(String label, VoidCallback onTap, {IconData? icon}) => Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
      child: SlantButton(label, onTap, wide: true, icon: icon),
    );
    final last = client.lastTrained;
    final history = [
      if (recent.isNotEmpty) ...[
        const SectionTitle('Their workouts'),
        for (final summary in recent)
          WorkoutBlock(
            summary,
            key: ValueKey(summary.id),
            now: now,
            onTap: () => openPastWorkout(context, summary.id, source: _source),
          ),
        button(
          'All workouts',
          () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => WorkoutsPage(source: _source, title: widget.name),
            ),
          ),
        ),
      ],
    ];
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        words(
          client.kept
              ? 'Coaching has ended. They let you keep this.'
              : last == null
              ? 'No workouts yet.'
              : 'Last trained ${fullDay(DateTime.fromMillisecondsSinceEpoch(last), now)}.',
        ),
        if (grams != null)
          words(
            'Body weight: ${formatWeight(grams, pounds: settings.value.pounds)} ${weightUnit(pounds: settings.value.pounds)}.',
          ),
        if (client.kept) ...history,
        if (!client.kept) ...[
          for (final key in waiting.asked) _asked(context, key),
          for (final key in waiting.refused)
            words('Your change to ${_what(key)} was not taken: the day has passed or they changed it first.'),
          if (waiting.waiting.isNotEmpty) words('Your changes are waiting to be sent.'),
          const SectionTitle('This week'),
          for (var day = 0; day < 7; day++) _day(context, data, day),
          for (final change in week.coming)
            if (change.date.compareTo(dateText(daysFrom(weekStart(now), 7).last)) > 0)
              Ruled(
                onTap: () => _asWeek(change.date),
                child: Text(
                  '${fullDay(DateTime.parse(change.date), now)}: '
                  '${routines[change.routineId]?.name ?? 'Rest'}, only that day',
                ),
              ),
          button('Give a week', () => _give(data), icon: Icons.calendar_view_week_outlined),
          ...history,
        ],
        if (_offline != null) words(_offline!),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 32, 24, 0),
          child: SlantButton(client.kept ? 'Erase what you kept' : 'End coaching', () => _end(client), wide: true),
        ),
      ],
    );
  }

  String _what(String key) =>
      key.startsWith('date:') ? fullDay(DateTime.parse(key.substring(5)), today()) : 'their week';

  /// "Ask for it back": give what was there, or keep the change.
  Widget _asked(BuildContext context, String key) {
    Future<void> answer(bool giveBack) =>
        _change(() => store.bookAnswer(account: _account, relation: widget.relation, key: key, giveBack: giveBack));
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
      child: Material(
        color: context.colors.up,
        borderRadius: BorderRadius.circular(3),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              Text(
                '${widget.name} asks for ${_what(key)} back as it was.',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              MainButton('Give it back', () => answer(true)),
              SlantButton('Keep my change', () => answer(false)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _day(BuildContext context, _Data data, int day) {
    final plan = data.week.days[day];
    final routine = data.routines[plan.routineId];
    final under = [
      if (routine != null) '${routineMinutes(routine, data.exercises)} min',
      if (plan.changed) 'only this time',
      if (plan.doneWorkout != null) 'done',
    ].join(', ');
    return DayRow(
      day: weekdayNames[day].substring(0, 3),
      name: routine?.name ?? 'Rest',
      under: under.isEmpty ? null : under,
      picture: routine == null ? null : routinePicture(routine, data.exercises),
      trailing: Icons.more_horiz,
      off: routine == null,
      lifted: day == today().weekday - 1,
      onTap: () => plan.changed ? _asWeek(plan.date) : _options(data, day),
    );
  }

  /// A date with a change of its own goes back to the week before anything else is done with it.
  Future<void> _asWeek(String date) async {
    final yes = await confirm(
      context,
      title: fullDay(DateTime.parse(date), today()),
      body: 'This day was changed just once. Go back to what the week says?',
      action: 'Back to the week',
    );
    if (!yes || !mounted) return;
    await _change(() => store.bookAsWeek(account: _account, relation: widget.relation, date: date));
  }

  Future<void> _options(_Data data, int day) async {
    final days = data.week.week?.days ?? List<int?>.filled(7, null);
    final routine = data.routines[days[day]];
    final chosen = await chooseDayOption(
      context,
      day: day,
      routine: routine,
      exercises: data.exercises,
      also: [
        for (var i = 0; i < 7; i++)
          if (i != day && days[i] == days[day]) weekdayNames[i],
      ],
      copy: 'Only for ${widget.name}',
    );
    if (!mounted || chosen == null) return;
    final relation = widget.relation;
    Future<void> set(Routine? routine, String note) => _change(
      () =>
          store.bookSetDay(account: _account, relation: relation, day: day, routine: routine, today: dateText(today())),
      note,
    );
    switch (chosen) {
      case 'put':
        final choice = await pickWorkout(context, title: weekdayNames[day], about: 'Every week from now on.');
        if (choice == null || !mounted) return;
        Routine? picked = choice.routine;
        if (picked == null &&
            !await attempt(context, () async => picked = (await choice.plan!.open()).routines.single)) {
          return;
        }
        await set(picked, '${picked!.name} is on ${weekdayNames[day]} now');
      case 'rest':
        await set(null, '${weekdayNames[day]} is a rest day now');
      case 'move':
        final names = [for (final id in days) data.routines[id]?.name];
        final to = await chooseSwap(context, names, day);
        if (to == null || !mounted) return;
        await _change(
          () => store.bookSwap(account: _account, relation: relation, a: day, b: to, today: dateText(today())),
          'Swapped ${weekdayNames[day]} and ${weekdayNames[to]}',
        );
      case 'edit':
        final changed = await Navigator.push(
          context,
          MaterialPageRoute<Routine>(builder: (_) => RoutineEditor.of(routine!, lookUp: _source.exercise)),
        );
        if (changed == null || !mounted) return;
        await _change(() => store.bookSaveRoutine(account: _account, relation: relation, routine: changed));
    }
  }

  Future<void> _give(_Data data) async {
    final plan = await pickWeek(context, widget.name);
    if (plan == null || !mounted) return;
    final current = data.week.week;
    if (current != null) {
      final yes = await confirmReplace(
        context,
        weekNames(current, data.routines),
        [for (var i = 0; i < 7; i++) plan.week.isEmpty ? null : _named(plan, i)],
        oldName: current.name,
        nextName: plan.title,
        replacing: true,
        changes: false,
        canSave: false,
        title: 'Give ${widget.name} this week?',
        about: 'It takes the place of theirs when their phone next connects. Their history stays.',
        action: 'Give this week',
      );
      if (yes != Take.now || !mounted) return;
    }
    await _change(
      () => store.bookGive(account: _account, relation: widget.relation, plan: plan),
      '${plan.title} is their week now',
    );
  }

  String? _named(Plan plan, int day) {
    final at = plan.week[day];
    return at == null ? null : plan.routines[at].name;
  }

  Future<void> _end(CoachClient client) async {
    final yes = await confirm(
      context,
      title: client.kept ? 'Erase what you kept?' : 'End coaching with ${client.name}?',
      body: client.kept
          ? 'What ${client.name} shared is removed from this phone.'
          : 'We delete our copy, and this app deletes yours. ${client.name} keeps their week. '
                'We can’t undo what you saved elsewhere.',
      action: client.kept ? 'Erase' : 'End coaching',
    );
    if (!yes || !mounted) return;
    final navigator = Navigator.of(context);
    if (await attempt(context, () => coaching!.drop(client))) navigator.pop();
  }
}

/// A week to give: one of the trainer's own, or a plan.
Future<Plan?> pickWeek(BuildContext context, String name) async {
  final weeks = await store.weeks();
  final routines = (await loadRoutines()).byId;
  if (!context.mounted) return null;
  final own = [
    for (final week in weeks)
      if (week.days.any((d) => routines[d] != null)) week,
  ];
  return openSheet<Plan>(context, (context) {
    return PagedPlans(
      shrinkWrap: true,
      filter: planFilter(),
      row: (card) => DayRow(
        name: card.title,
        under: daysAWeek(card.days),
        picture: card.picture,
        pictureFirst: true,
        trailing: Icons.chevron_right,
        onTap: () async {
          final plan = await card.open();
          if (context.mounted) Navigator.pop(context, plan);
        },
      ),
      leading: [
        SheetTitle('A week for $name', about: 'One of yours, or a plan.'),
        if (own.isNotEmpty) const SectionTitle('My weeks'),
        for (final week in own)
          DayRow(
            name: week.name,
            under: daysAWeek(week.days.nonNulls.length),
            trailing: Icons.chevron_right,
            onTap: () => Navigator.pop(context, weekPlan(week, routines)),
          ),
        const SectionTitle('Plans'),
      ],
    );
  });
}

/// A saved week as a plan.
Plan weekPlan(Week week, Map<int, Routine> routines) {
  final used = <int>[];
  final days = [
    for (final id in week.days)
      if (routines[id] == null) null else used.contains(id) ? used.indexOf(id!) : (used..add(id!)).length - 1,
  ];
  return Plan(
    title: week.name,
    about: '',
    author: '',
    place: Place.gym,
    days: days.nonNulls.length,
    week: days,
    routines: [for (final id in used) routines[id]!],
  );
}
