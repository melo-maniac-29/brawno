import 'package:fit_app/meet/make_page.dart';
import 'package:fit_app/meet/meet_page.dart';
import 'package:fit_app/meet/meet.dart';
import 'package:fit_app/app.dart';
import 'package:fit_app/coach/changes.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/plans/find_page.dart';
import 'package:fit_app/plans/share_page.dart';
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
import 'package:fit_app/workout/routine_editor.dart';
import 'package:fit_app/workout/routine_page.dart';
import 'package:material_ui/material_ui.dart';

/// A plan of one's own before anything is on it.
const ownPlan = Week(id: 0, name: 'My own plan', days: [null, null, null, null, null, null, null], active: false);

typedef _Data = ({Week week, Routines routines});

/// Seven days, each a workout or rest: the plan in use, the one with [id], or a [draft] that is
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

  /// The plan shown, once it is found, so it stays the same one while it changes.
  late int? _id = widget.id;
  var _busy = false;
  var _deleted = false;

  /// Something was put on the draft here, so leaving asks first.
  var _touched = false;

  /// Still shown while the page leaves, once its plan is deleted.
  _Data? _last;

  Future<_Data> _load() async {
    final weeks = await store.weeks();
    final week = _draft ?? weeks.where((w) => _id == null ? w.active : w.id == _id).firstOrNull;
    if (week == null) throw StateError('That plan does not exist');
    if (_draft == null) _id = week.id;
    return (week: week, routines: await loadRoutines());
  }

  static Week _with(Week week, {String? name, List<int?>? days}) =>
      Week(id: week.id, name: name ?? week.name, days: days ?? week.days, active: week.active);

  /// Makes the change at once, on a draft in hand or for every week from now on, and says what
  /// happened, with the way back. [added] is a workout the change added to the person's own.
  Future<void> _change(Week before, Week after, String note, {Routine? added}) async {
    final messenger = ScaffoldMessenger.of(context);
    final saved = _draft == null;
    Removed? removed;
    if (!saved) {
      setState(() {
        _draft = after;
        _touched = true;
      });
    } else {
      // Read again: the plan may have changed while the choice was open, as by a trainer. Only
      // what this change touches is put on it, and nothing where that has changed too.
      var stale = false;
      if (!await attempt(context, () async {
        final now = (await store.weeks()).where((w) => w.id == before.id).firstOrNull;
        if (now == null) throw StateError('That plan does not exist');
        final renamed = before.name != after.name;
        final touched = [
          for (var i = 0; i < 7; i++)
            if (before.days[i] != after.days[i]) i,
        ];
        stale = renamed && now.name != before.name || touched.any((i) => now.days[i] != before.days[i]);
        if (stale) {
          if (added != null) await store.dropUnusedRoutine(routine: added);
          return;
        }
        final days = [...now.days];
        for (final i in touched) {
          days[i] = after.days[i];
        }
        before = now;
        after = _with(now, name: renamed ? after.name : null, days: days);
        removed = await store.changeWeek(week: after, todayDate: dateText(today()));
      })) {
        return;
      }
      dataChanged.value++;
      if (stale) {
        return showNote(messenger, 'The plan changed meanwhile, so nothing was saved. This is how it is now.');
      }
    }
    showNote(
      messenger,
      note,
      undo: () => _undo(messenger, before, after, removed, added),
      only: saved ? (changes: dataChanged, holds: () => _stillStands(before, after)) : null,
    );
  }

  /// Whether the days "Undo" would write still hold what the change put there, and not something
  /// that came in since, as a trainer's change does.
  static Future<bool> _stillStands(Week before, Week after) async {
    final now = (await store.weeks()).where((w) => w.id == before.id).firstOrNull;
    return now != null &&
        Iterable<int>.generate(7).every((i) => before.days[i] == after.days[i] || now.days[i] == after.days[i]);
  }

  /// Puts back what [_change] changed, and nothing else: the plan may have changed since.
  Future<void> _undo(
    ScaffoldMessengerState messenger,
    Week before,
    Week after,
    Removed? removed,
    Routine? added,
  ) async {
    try {
      if (widget.draft != null && before.id == 0) {
        if (!mounted) return;
        final renamed = before.name != after.name, now = _draft!;
        setState(
          () => _draft = _with(
            now,
            name: renamed ? before.name : null,
            days: [for (var i = 0; i < 7; i++) before.days[i] == after.days[i] ? now.days[i] : before.days[i]],
          ),
        );
      } else {
        final undone = await store.undoWeek(
          before: before,
          after: after,
          removed: removed,
          todayDate: dateText(today()),
        );
        if (!undone) {
          showNote(messenger, 'The plan has changed since. Nothing was undone.');
          return;
        }
      }
      if (added != null) await store.dropUnusedRoutine(routine: added);
      dataChanged.value++;
    } on Object catch (e) {
      showNote(messenger, errorText(e));
    }
  }

  void _open(Widget page) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

  Future<void> _leave() async {
    final leave = await confirm(
      context,
      title: 'Leave without saving?',
      body: 'This plan is not kept.',
      action: 'Leave',
      cancel: 'Go on with it',
    );
    if (leave && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_touched || _draft == null,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) _leave();
    },
    child: Material(
      child: Loader(
        of: _draft,
        header: const SafeArea(child: PageHead()),
        load: () async => _deleted ? _last! : _last = await _load(),
        builder: (context, data) => Scaffold(
          body: SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const PageHead(),
                Expanded(child: _days(context, data)),
              ],
            ),
          ),
          // The button stays at the bottom, where a note lands above it and not on it.
          bottomNavigationBar: SafeArea(child: _foot(context, data)),
        ),
      ),
    ),
  );

  Widget _days(BuildContext context, _Data data) {
    final week = data.week;
    final draft = _draft != null;
    final says = draft
        ? 'Tap a day and put a workout on it.'
        : week.active
        ? 'Every week the same, until you change it.'
        : 'Kept for later. You follow another plan now.';
    // With no plan in use there is no other one to speak of.
    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        PageTitle(week.name),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
          child: Text(says, style: AppType.text.copyWith(color: context.colors.dim)),
        ),
        if (week.active && !draft) const ChangeNotes(),
        for (var day = 0; day < 7; day++) _day(context, data, day),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
          child: Wrap(
            spacing: 32,
            children: [
              QuietAction('Another name', () => _rename(week)),
              if (!draft) ...[
                QuietAction('Send it', () => _open(SharePage(weekId: week.id))),
                QuietAction('Delete', () => _delete(week)),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _day(BuildContext context, _Data data, int day) {
    final routine = data.routines.byId[data.week.days[day]];
    final minutes = routine == null ? 0 : routineMinutes(routine, data.routines.exercises);
    // A planned workout with others stands on its date of this week; the plan under it is as it was.
    final date = daysFrom(weekStart(today()), 7)[day];
    final meet = _draft == null && data.week.active && !date.isBefore(today()) ? meets?.on(date).firstOrNull : null;
    if (meet != null) {
      final at = meets!.startOn(meet, date)!;
      final names = meet.withMe(meets!.me, at);
      final with_ = '${timeOfDayText(at)}${names.isEmpty ? '' : ' with ${namesOf(names)}'}';
      return PlanDayRow(
        day: day,
        name: meet.title,
        under: with_,
        says: '${weekdayNames[day]}, ${meet.title}, $with_, open',
        onTap: () => _open(MeetPage(meet.id)),
      );
    }
    return PlanDayRow(
      day: day,
      name: routine?.name,
      under: routine == null ? null : '$minutes min',
      says: routine == null
          ? '${weekdayNames[day]}, rest, add a workout'
          : '${weekdayNames[day]}, ${routine.name}, ${plural(minutes, 'minute')}, change',
      onTap: () => _tap(data, day),
    );
  }

  Future<void> _tap(_Data data, int day) async {
    final week = data.week;
    final routine = data.routines.byId[week.days[day]];
    // A rest day has one thing to offer.
    if (routine == null) return _put(week, day);
    final chosen = await chooseDayOption(
      context,
      day: day,
      routine: routine,
      exercises: data.routines.exercises,
      also: [
        for (var i = 0; i < 7; i++)
          if (i != day && week.days[i] == week.days[day]) weekdayNames[i],
      ],
      // Those of a plan kept for later are in no list, so their page is reached from here.
      more: [
        if (_draft == null && !week.active) ('open', null, 'Open this workout', 'Start, send, copy or delete'),
        if (meets != null && _draft == null && week.active)
          ('together', null, 'Train together', 'Ask friends for a day'),
      ],
    );
    if (!mounted || chosen == null) return;
    switch (chosen) {
      case 'put':
        await _put(week, day);
      case 'move':
        await _move(data, day);
      case 'edit':
        _open(RoutineEditor(id: routine.id));
      case 'open':
        _open(RoutinePage(routine.id));
      case 'together':
        final ahead = (day - (today().weekday - 1)) % 7;
        await openMake(
          context,
          day: daysFrom(today(), 7)[ahead],
          routine: (name: routine.name, save: () async => routine.id),
        );
      case 'rest':
        await _set(week, day, null, '${weekdayNames[day]} is a rest day now');
    }
  }

  Future<void> _set(Week week, int day, int? routine, String note, {Routine? added}) =>
      _change(week, _with(week, days: [...week.days]..[day] = routine), note, added: added);

  Future<void> _put(Week week, int day) async {
    final choice = await pickWorkout(context, title: '${weekdayNames[day]}s', about: 'Every week from now on.');
    if (choice == null || !mounted) return;
    var id = 0;
    // Set when the choice was not among the person's workouts yet, so Undo can take it out again.
    Routine? added;
    if (!await attempt(context, () async {
          final had = {for (final r in await store.routines()) r.id};
          id = await routineOf(choice);
          if (!had.contains(id)) added = (await store.routines()).firstWhere((r) => r.id == id);
        }) ||
        !mounted) {
      return;
    }
    final name = choice.routine?.name ?? choice.plan!.title;
    await _set(week, day, id, '$name is on ${weekdayNames[day]}s now', added: added);
  }

  Future<void> _move(_Data data, int from) async {
    final week = data.week;
    final to = await chooseSwap(context, weekNames(week, data.routines.byId), from);
    if (to == null || !mounted) return;
    final days = [...week.days];
    days[to] = week.days[from];
    days[from] = week.days[to];
    await _change(week, _with(week, days: days), '${weekdayNames[from]} and ${weekdayNames[to]} changed places');
  }

  Future<void> _rename(Week week) async {
    final name = await askName(context, title: 'Name of the plan', name: week.name);
    if (name == null || name == week.name || !mounted) return;
    await _change(week, _with(week, name: name), 'Your plan is called $name now');
  }

  Future<void> _delete(Week week) async {
    final yes = await confirm(
      context,
      title: 'Delete this plan?',
      body: week.active
          ? 'You have no plan until you choose one. Your workouts and what you did stay.'
          : 'Your workouts and what you did stay.',
      action: 'Delete',
    );
    if (!yes || !mounted) return;
    final navigator = Navigator.of(context);
    // Nothing is left to undo in a plan that is gone.
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    _deleted = true;
    if (!await attempt(context, () => store.deleteWeek(id: week.id))) {
      _deleted = false;
      return;
    }
    navigator.pop();
    dataChanged.value++;
  }

  Future<void> _keepForLater() async {
    if (_busy) return;
    _busy = true;
    final navigator = Navigator.of(context);
    final saved = await attempt(context, () => store.saveWeek(week: _draft!, todayDate: dateText(today())));
    _busy = false;
    if (!saved) return;
    await goHome(navigator, tab: HomeTab.plans);
  }

  Widget _foot(BuildContext context, _Data data) {
    final week = data.week;
    final use = week.days.every((d) => d == null) ? null : () => _use(week, data.routines);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _draft != null
            ? [
                BigButton('Use this plan', use),
                Center(child: QuietAction('Keep for later', _keepForLater, centred: true)),
              ]
            : [
                if (week.active)
                  BigButton('Find another plan', () => _open(const FindPage()), kind: BigKind.second)
                else
                  BigButton('Use this plan', use),
              ],
      ),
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
      // A saved plan is kept already.
      later: week.id != 0
          ? null
          : () {
              _busy = false;
              return _keepForLater();
            },
    );
    _busy = false;
  }
}

/// One of the seven days of a plan, one's own or a client's: the workout [name], or rest.
class PlanDayRow extends StatelessWidget {
  const PlanDayRow({super.key, required this.day, this.name, this.under, required this.says, required this.onTap});

  /// 0 is Monday.
  final int day;
  final String? name, under;

  /// What the screen reader hears.
  final String says;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dim = context.colors.dim;
    final dayName = Text(weekdayNames[day].substring(0, 3), style: AppType.text.copyWith(color: dim));
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        name == null
            ? Text('Rest', style: AppType.text.copyWith(color: dim))
            : Text(name!, style: AppType.weight(650, 17)),
        if (under != null) Text(under!, style: AppType.small.copyWith(color: dim)),
      ],
    );
    return Semantics(
      container: true,
      button: true,
      label: says,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
          child: Row(
            children: [
              // With large words the day stands above the name.
              if (!isBigText(context)) SizedBox(width: 44, child: dayName),
              Expanded(
                child: isBigText(context)
                    ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [dayName, words])
                    : words,
              ),
              if (name == null) Glyph(Glyphs.plus, size: 16, color: dim),
            ],
          ),
        ),
      ),
    );
  }
}
