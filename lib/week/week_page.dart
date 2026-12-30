import 'package:fit_app/app.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/plans/share_page.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/rows.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/week/day_sheet.dart';
import 'package:fit_app/week/week.dart';
import 'package:fit_app/workout/routine_editor.dart';
import 'package:material_ui/material_ui.dart';

typedef _Data = ({Week week, Routines routines, List<DayPlan> done, int today});

/// Seven days, each a workout or rest: the week in use, the one with [id], or a [draft] that is
/// saved only when asked to.
class WeekPage extends StatefulWidget {
  const WeekPage({super.key, this.id, this.draft});
  final int? id;
  final Week? draft;

  @override
  State<WeekPage> createState() => _WeekPageState();
}

class _WeekPageState extends State<WeekPage> {
  late Week? _draft = widget.draft;

  /// The week shown, once it is found, so it stays the same one while it changes.
  late int? _id = widget.id;
  var _busy = false;
  var _deleted = false;

  /// Still shown while the page leaves, once its week is deleted.
  _Data? _last;

  Future<_Data> _load() async {
    final weeks = await store.weeks();
    final week = _draft ?? weeks.where((w) => _id == null ? w.active : w.id == _id).firstOrNull;
    if (week == null) throw StateError('That week does not exist');
    if (_draft == null) _id = week.id;
    final now = today();
    return (
      week: week,
      routines: await loadRoutines(),
      // What has been done this week, which only the week in use can show.
      done: week.active ? await viewWeek(now) : const <DayPlan>[],
      today: now.weekday - 1,
    );
  }

  Week _with(Week week, {String? name, List<int?>? days}) =>
      Week(id: week.id, name: name ?? week.name, days: days ?? week.days, active: week.active);

  /// Changes a draft in hand, or a saved week at once and for every week from now on.
  Future<void> _change(Week week) async {
    if (_draft != null) return setState(() => _draft = week);
    if (await attempt(context, () => store.saveWeek(week: week, todayDate: dateText(today())))) dataChanged.value++;
  }

  /// The button stays at the bottom of the page, where a note lands above it and not on it.
  @override
  Widget build(BuildContext context) => Material(
    child: Loader(
      of: _draft,
      header: const SafeArea(child: PageTop(title: 'Week', back: true)),
      load: () async => _deleted ? _last! : _last = await _load(),
      builder: (context, data) => Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              PageTop(title: _draft != null ? 'New week' : (data.week.active ? 'My week' : 'Saved week'), back: true),
              Expanded(child: _days(context, data)),
            ],
          ),
        ),
        bottomNavigationBar: SafeArea(child: _foot(context, data)),
      ),
    ),
  );

  Widget _days(BuildContext context, _Data data) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final week = data.week;
    final says = _draft != null
        ? 'Tap a day to change it. Nothing is saved until you say so.'
        : week.active
        ? 'It repeats every week until you change it. Miss a day and the app asks if you want to do it today.'
        : 'This week is not in use. Changes are kept with it.';
    return ListView(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
          child: Row(
            spacing: 16,
            children: [
              Expanded(child: Text(week.name, style: text.titleSmall)),
              SlantButton('Rename', () => _rename(week)),
            ],
          ),
        ),
        for (var day = 0; day < 7; day++) _day(context, data, day),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
          child: Text(says, style: text.bodySmall!.copyWith(color: c.dim)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: _draft != null
                ? [SlantButton('Save for later', _saveForLater)]
                : [
                    SlantButton('My weeks', _myWeeks),
                    SlantButton(
                      'Share',
                      () =>
                          Navigator.push(context, MaterialPageRoute<void>(builder: (_) => SharePage(weekId: week.id))),
                    ),
                    SlantButton('Delete', () => _delete(week)),
                  ],
          ),
        ),
      ],
    );
  }

  Widget _day(BuildContext context, _Data data, int day) {
    final routine = data.routines.byId[data.week.days[day]];
    final done = data.done.isNotEmpty && data.done[day].doneWorkout != null;
    final under = [
      if (routine != null) '${routineMinutes(routine, data.routines.exercises)} min',
      if (done) 'done',
    ].join(', ');
    return DayRow(
      day: weekdayNames[day].substring(0, 3),
      name: routine?.name ?? 'Rest',
      under: under.isEmpty ? null : under,
      picture: routine == null ? null : routinePicture(routine, data.routines.exercises),
      trailing: Icons.more_horiz,
      off: routine == null,
      lifted: data.week.active && day == data.today,
      onTap: () => _options(data, day),
    );
  }

  Future<void> _options(_Data data, int day) async {
    final week = data.week;
    final routine = data.routines.byId[week.days[day]];
    final also = [
      for (var i = 0; i < 7; i++)
        if (i != day && week.days[i] == week.days[day]) weekdayNames[i],
    ];
    final chosen = await chooseOption<String>(
      context,
      title: weekdayNames[day],
      about: routine == null ? 'Rest day' : '${routine.name}, ${routineMinutes(routine, data.routines.exercises)} min',
      options: [
        ('put', Icons.swap_horiz, routine == null ? 'Put a workout here' : 'Put another workout here', null),
        if (routine != null) ...[
          ('move', Icons.swap_vert, 'Move to another day', 'The two days swap places'),
          (
            'edit',
            Icons.edit_outlined,
            'Change the exercises',
            also.isEmpty ? 'Only in your copy' : 'Changes it on ${also.join(' and ')} too',
          ),
          ('rest', Icons.dark_mode_outlined, 'Make it a rest day', null),
        ],
      ],
    );
    if (!mounted || chosen == null) return;
    switch (chosen) {
      case 'put':
        await _put(week, day);
      case 'move':
        await _move(data, day);
      case 'edit':
        await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => RoutineEditor(id: routine!.id)));
      case 'rest':
        await _set(week, day, null, '${weekdayNames[day]} is a rest day now');
    }
  }

  Future<void> _set(Week week, int day, int? routine, String note) async {
    final messenger = ScaffoldMessenger.of(context);
    await _change(_with(week, days: [...week.days]..[day] = routine));
    showNote(messenger, note);
  }

  Future<void> _put(Week week, int day) async {
    final choice = await pickWorkout(context, title: weekdayNames[day], about: 'Every week from now on.');
    if (choice == null || !mounted) return;
    var id = 0;
    if (!await attempt(context, () async => id = await routineOf(choice)) || !mounted) return;
    await _set(week, day, id, '${choice.routine?.name ?? choice.plan!.title} is on ${weekdayNames[day]} now');
  }

  Future<void> _move(_Data data, int from) async {
    final week = data.week;
    final names = weekNames(week, data.routines.byId);
    final to = await chooseOption<int>(
      context,
      title: 'Move ${names[from]}',
      about: 'Pick the day. The two days swap places.',
      options: [
        for (var i = 0; i < 7; i++)
          if (i != from)
            (
              i,
              names[i] == null ? Icons.dark_mode_outlined : Icons.fitness_center,
              weekdayNames[i],
              names[i] ?? 'Rest',
            ),
      ],
    );
    if (to == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final days = [...week.days];
    days[to] = week.days[from];
    days[from] = week.days[to];
    await _change(_with(week, days: days));
    showNote(messenger, 'Swapped ${weekdayNames[from]} and ${weekdayNames[to]}');
  }

  Future<void> _rename(Week week) async {
    final name = await askName(context, title: 'Name of the week', name: week.name);
    if (name == null || !mounted) return;
    await _change(_with(week, name: name));
  }

  void _myWeeks() {
    plansPart.value = PlansPart.mine;
    goHome(Navigator.of(context), tab: HomeTab.plans);
  }

  Future<void> _delete(Week week) async {
    final yes = await confirm(
      context,
      title: 'Delete ${week.name}?',
      body: week.active
          ? 'You will have no week until you pick one. Your routines and past workouts stay.'
          : 'Its routines and your past workouts stay.',
      action: 'Delete',
    );
    if (!yes || !mounted) return;
    final navigator = Navigator.of(context);
    _deleted = true;
    if (!await attempt(context, () => store.deleteWeek(id: week.id))) {
      _deleted = false;
      return;
    }
    navigator.pop();
    dataChanged.value++;
  }

  Future<void> _saveForLater() async {
    if (_busy) return;
    _busy = true;
    final navigator = Navigator.of(context);
    final saved = await attempt(context, () => store.saveWeek(week: _draft!, todayDate: dateText(today())));
    _busy = false;
    if (!saved) return;
    plansPart.value = PlansPart.mine;
    await goHome(navigator, tab: HomeTab.plans);
  }

  Widget _foot(BuildContext context, _Data data) {
    final week = data.week;
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: context.colors.line)),
      ),
      child: week.active
          ? MainButton('Change the whole week', () {
              plansPart.value = PlansPart.week;
              goHome(Navigator.of(context), tab: HomeTab.plans);
            })
          : MainButton('Use this week', week.days.every((d) => d == null) ? null : () => _use(week, data.routines)),
    );
  }

  Future<void> _use(Week week, Routines routines) async {
    if (_busy) return;
    _busy = true;
    await takeWeek(
      context,
      name: week.name,
      next: weekNames(week, routines.byId),
      use: () async {
        final now = dateText(today());
        final id = week.id != 0 ? week.id : await store.saveWeek(week: week, todayDate: now);
        await store.useWeek(id: id, todayDate: now);
      },
      // A saved week is kept already.
      later: week.id != 0
          ? null
          : () {
              _busy = false;
              return _saveForLater();
            },
    );
    _busy = false;
  }
}
