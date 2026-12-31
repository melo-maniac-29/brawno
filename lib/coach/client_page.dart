/// One client: their plan as one's own is shown, to be changed with the same rows and sheets,
/// another plan to give them, what they have done, and the way to end it.
library;

import 'package:fit_app/app.dart';
import 'package:fit_app/coach/coach.dart';
import 'package:fit_app/coach/give_page.dart';
import 'package:fit_app/coach/source.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/week/day_sheet.dart';
import 'package:fit_app/week/week.dart';
import 'package:fit_app/week/week_page.dart';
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
  CoachWeight? weight,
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

  /// The name in a sentence about them: the first, unless another client has it too.
  String get _first {
    String first(String name) => name.split(' ').first;
    final shared = coaching!.clients.where((c) => first(c.name) == first(widget.name)).length > 1;
    return shared ? widget.name : first(widget.name);
  }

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
      if (p.code == 'not_found') return _gone();
      if (mounted) setState(() => _offline = p.sentence);
    }
  }

  /// Either they have ended it, which the list of clients tells, or the service has nothing of
  /// coaching.
  Future<void> _gone() async {
    String? says;
    try {
      await coaching!.refresh();
      says = 'Nothing new could be read about $_first.';
    } on Problem catch (p) {
      says = p.code == 'not_found' ? noCoaching : p.sentence;
    }
    // Where they are gone, the page says that alone.
    if (mounted && _client != null) setState(() => _offline = says);
  }

  Future<WeekOverview> _week() {
    final days = daysFrom(weekStart(today()), 14);
    return store.viewWeek(
      account: _account,
      relation: widget.relation,
      dayStartsMs: Int64List.fromList([for (final d in days.take(8)) d.millisecondsSinceEpoch]),
      dates: [for (final d in days.take(7)) dateText(d)],
      nextDates: [for (final d in days.skip(7)) dateText(d)],
      today: today().weekday - 1,
    );
  }

  Future<_Data?> _load() async {
    final client = _client;
    if (client == null || coaching!.online.accountId != _account) return null;
    final relation = widget.relation;
    final week = await _week();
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
      waiting: await store.bookWaiting(account: _account, relation: relation, today: dateText(today())),
      recent: await _source.workouts(limit: 2),
      weight: await store.bookWeight(account: _account, relation: relation),
    );
  }

  /// Makes a change here, which shows at once and is sent when it can be.
  Future<void> _change(Future<void> Function() change, [String? note]) async {
    final messenger = ScaffoldMessenger.of(context);
    // What was on the page may be why it was refused.
    if (!await attempt(context, change)) return _changed();
    if (note != null) showNote(messenger, note);
    await coaching!.changed();
  }

  /// What [week] has on [days], to see whether it changed while a choice about it was open.
  String _on(WeekOverview week, List<int> days) {
    final routines = {for (final r in week.routines) r.id: r};
    return [
      for (final day in days)
        if (routines[week.week?.days[day]] case final r?)
          [
            r.name,
            for (final e in r.exercises) ...[
              e.exerciseId,
              for (final s in e.sets)
                '${s.setType} ${s.target.reps} ${s.repsMax} ${s.target.durationS} ${s.target.distanceM} ${s.restS}',
            ],
          ].join(',')
        else
          'rest',
    ].join('|');
  }

  /// Makes a change to [days] chosen while [shown] was on the page, unless the client's own change
  /// came in meanwhile: that is never written over without a word.
  Future<void> _changeDays(WeekOverview shown, List<int> days, Future<void> Function() change, [String? note]) async {
    final messenger = ScaffoldMessenger.of(context);
    String? now;
    if (!await attempt(context, () async => now = _on(await _week(), days)) || !mounted) return;
    if (now != _on(shown, days)) {
      showNote(messenger, 'Their plan changed meanwhile, so nothing was saved. This is how it is now.');
      return;
    }
    await _change(change, note);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PageHead(),
          Expanded(
            child: Loader(
              of: _held,
              load: _load,
              builder: (context, data) => data == null ? const Say('Coaching with them has ended.') : _page(data),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _page(_Data data) {
    final (:client, :week, :routines, :exercises, :waiting, :recent, :weight) = data;
    final dim = AppType.text.copyWith(color: context.colors.dim);
    final now = today();
    Widget words(String text, {TextStyle? style, double below = 8}) => Padding(
      padding: EdgeInsets.fromLTRB(24, 0, 24, below),
      child: Text(text, style: style ?? dim),
    );
    Widget action(String label, VoidCallback onTap) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Align(alignment: Alignment.centerLeft, child: QuietAction(label, onTap)),
    );
    final last = client.lastTrained;
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        PageTitle(widget.name),
        words(
          [
            last == null
                ? 'No workouts yet.'
                : 'Last trained ${relativeDay(DateTime.fromMillisecondsSinceEpoch(last), now, inText: true)}.',
            if (weight != null)
              'Body weight: ${formatWeight(weight.grams, pounds: settings.value.pounds)} '
                  '${weightUnit(pounds: settings.value.pounds)}'
                  '${weight.atMs == null ? '' : ', ${relativeDay(dayOf(weight.atMs!), now, inText: true)}'}.',
          ].join(' '),
        ),
        if (waiting.asked.isNotEmpty) ...[SectionTitle('$_first asks'), for (final ask in waiting.asks) ..._asked(ask)],
        for (final key in waiting.refused)
          words('Your change to ${_what(key)} was not taken: the day has passed or they changed it first.'),
        SectionTitle('$_first’s plan'),
        for (var day = 0; day < 7; day++) _day(data, day),
        for (final change in week.coming)
          if (change.date.compareTo(dateText(daysFrom(weekStart(now), 7).last)) > 0)
            ValueRow(
              fullDay(DateTime.parse(change.date), now),
              under: '${routines[change.routineId]?.name ?? 'Rest'}, only that day',
              onTap: () => _asWeek(change.date),
            ),
        if (waiting.waiting.isNotEmpty) words('Your changes go out when you are connected.'),
        action(week.week == null ? 'Give a plan' : 'Give another plan', () => _give(data)),
        if (recent.isNotEmpty) ...[
          const SectionTitle('Workouts'),
          for (final summary in recent)
            WorkoutRow(
              summary,
              key: ValueKey(summary.id),
              now: now,
              onTap: () => openPastWorkout(context, summary.id, source: _source),
            ),
          action(
            'All workouts',
            () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => WorkoutsPage(source: _source, title: widget.name),
              ),
            ),
          ),
        ],
        if (_offline != null) words(_offline!),
        const SizedBox(height: 24),
        action('End coaching', () => _end(client)),
      ],
    );
  }

  String _what(String key) =>
      key.startsWith('date:') ? fullDay(DateTime.parse(key.substring(5)), today()) : 'their plan';

  /// "Ask for it back": give what was there, or keep the change.
  List<Widget> _asked(CoachChange ask) {
    Future<void> answer(bool giveBack) =>
        _change(() => store.bookAnswer(account: _account, relation: widget.relation, key: ask.key, giveBack: giveBack));
    final days = [
      for (final d in ask.days)
        '${weekdayNames[d.day]} back as it was: '
            '${d.old == null
                ? 'a rest day'
                : d.old == d.new_
                ? '${d.old} with the old exercises'
                : d.old}.',
    ];
    final named = ask.days.isEmpty ? _what(ask.key) : ask.days.map((d) => weekdayNames[d.day]).join(' and ');
    return [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Text(days.isEmpty ? '${_what(ask.key)} back as it was.' : days.join('\n'), style: AppType.text),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Wrap(
          spacing: 32,
          children: [
            QuietAction('Give it back', () => answer(true), says: 'Give $named back'),
            QuietAction('Keep my change', () => answer(false), says: 'Keep my change of $named'),
          ],
        ),
      ),
    ];
  }

  Widget _day(_Data data, int day) {
    final plan = data.week.days[day];
    final routine = data.routines[plan.routineId];
    final minutes = routine == null ? 0 : routineMinutes(routine, data.exercises);
    final done = plan.doneWorkout != null;
    final under = [
      if (routine != null) '$minutes min',
      if (plan.changed) 'only this week',
      if (done) 'done',
    ].join(', ');
    return PlanDayRow(
      day: day,
      name: routine?.name,
      under: under.isEmpty ? null : under,
      says: [
        weekdayNames[day],
        routine?.name ?? 'rest',
        if (routine != null) plural(minutes, 'minute'),
        plan.changed
            ? 'only this week'
            : routine == null
            ? 'add a workout'
            : 'every week',
        if (done) 'done',
      ].join(', '),
      onTap: () => plan.changed ? _asWeek(plan.date) : _options(data, day),
    );
  }

  /// A date with a change of its own goes back to the week before anything else is done with it.
  Future<void> _asWeek(String date) async {
    final yes = await confirm(
      context,
      title: fullDay(DateTime.parse(date), today()),
      body: 'Only this day was changed. Go back to what the plan says?',
      action: 'Back to the plan',
      cancel: 'Keep the change',
    );
    if (!yes || !mounted) return;
    await _change(() => store.bookAsWeek(account: _account, relation: widget.relation, date: date));
  }

  Future<void> _options(_Data data, int day) async {
    final days = data.week.week?.days ?? List<int?>.filled(7, null);
    final routine = data.routines[days[day]];
    final relation = widget.relation;
    Future<void> set(Routine? routine, String note) => _changeDays(
      data.week,
      [day],
      () =>
          store.bookSetDay(account: _account, relation: relation, day: day, routine: routine, today: dateText(today())),
      note,
    );
    final every = 'For $_first, every week.';
    // The other days with the same workout: a change of its exercises is theirs too.
    final also = [
      for (var i = 0; i < 7; i++)
        if (routine != null && i != day && days[i] == days[day]) i,
    ];
    // A rest day has one thing to offer.
    final chosen = routine == null
        ? 'put'
        : await chooseDayOption(
            context,
            day: day,
            routine: routine,
            exercises: data.exercises,
            also: [for (final i in also) weekdayNames[i]],
            about: '${routine.name}, ${routineMinutes(routine, data.exercises)} min. $every',
            editSays: also.isEmpty
                ? 'Only for $_first. The weights stay $_first’s own'
                : 'Also on ${also.map((i) => '${weekdayNames[i]}s').join(' and ')}. The weights stay $_first’s own',
          );
    if (!mounted || chosen == null) return;
    switch (chosen) {
      case 'put':
        final choice = await pickWorkout(context, title: '${weekdayNames[day]}s', about: every);
        if (choice == null || !mounted) return;
        Routine? picked = choice.routine;
        if (picked == null &&
            !await attempt(context, () async => picked = (await choice.plan!.open()).routines.single)) {
          return;
        }
        if (!mounted) return;
        await set(picked, '${picked!.name} is on ${weekdayNames[day]}s now');
      case 'rest':
        await set(null, '${weekdayNames[day]} is a rest day now');
      case 'move':
        final names = [for (final id in days) data.routines[id]?.name];
        final to = await chooseSwap(context, names, day);
        if (to == null || !mounted) return;
        await _changeDays(
          data.week,
          [day, to],
          () => store.bookSwap(account: _account, relation: relation, a: day, b: to, today: dateText(today())),
          '${weekdayNames[day]} and ${weekdayNames[to]} changed places',
        );
      case 'edit':
        final changed = await Navigator.push(
          context,
          MaterialPageRoute<Routine>(builder: (_) => RoutineEditor.of(routine!, lookUp: _source.exercise)),
        );
        if (changed == null || !mounted) return;
        await _changeDays(data.week, [
          day,
          ...also,
        ], () => store.bookSaveRoutine(account: _account, relation: relation, routine: changed));
    }
  }

  Future<void> _give(_Data data) async {
    final current = data.week.week;
    final given = await Navigator.push(
      context,
      MaterialPageRoute<Plan>(builder: (_) => GivePage(_first, current: current)),
    );
    if (given == null || !mounted) return;
    await _changeDays(
      data.week,
      [for (var i = 0; i < 7; i++) i],
      () => store.bookGive(account: _account, relation: widget.relation, plan: given),
      '$_first gets “${given.title}” when their phone is next connected.',
    );
  }

  Future<void> _end(CoachClient client) async {
    final yes = await confirm(
      context,
      title: 'End coaching with $_first?',
      body:
          'You see nothing more of $_first’s training, and your copy is deleted, on any other phone of yours '
          'when it is next connected. $_first keeps the plan.',
      action: 'End coaching',
      cancel: 'Go on with $_first',
    );
    if (!yes || !mounted) return;
    final navigator = Navigator.of(context);
    if (await attempt(context, () => coaching!.drop(client))) navigator.pop();
  }
}
