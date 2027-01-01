/// "Train together": now or on a day, which workout, with whom. The days, the time and the workout are
/// filled in, and the button says what happens.
library;

import 'dart:async';
import 'dart:convert';

import 'package:fit_app/team/invite_page.dart' show openInvite;
import 'package:fit_app/app.dart';
import 'package:fit_app/meet/meet.dart';
import 'package:fit_app/online/person_page.dart' show PersonPlans;
import 'package:fit_app/online/push.dart';
import 'package:fit_app/meet/meet_page.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/profile_page.dart' show keptProfile;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/team/beside.dart';

import 'package:fit_app/team/session.dart';
import 'package:fit_app/team/entry.dart';
import 'package:fit_app/ui/face.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/week/week.dart';
import 'package:fit_app/week/day_sheet.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:material_ui/material_ui.dart';

const _timeKept = 'meetTime';

/// Opens the page, asking for an account and a name first. [now] where it is opened from today's workout.
Future<void> openMake(
  BuildContext context, {
  List<Person> withWhom = const [],
  DateTime? day,
  Meet? was,
  Startable? routine,
  bool now = false,
}) async {
  if (team == null || meets == null) return;

  try {
    if (!await readyForTeam(context) || !context.mounted) return;
  } on Object catch (e) {
    if (context.mounted) showError(context, e);
    return;
  }
  await Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => MakePage(withWhom: withWhom, day: day, was: was, routine: routine, now: now),
    ),
  );
}

typedef _Data = ({Routines routines, List<Person> friends, int? first, DateTime day});

class MakePage extends StatefulWidget {
  const MakePage({super.key, this.withWhom = const [], this.day, this.was, this.routine, this.now = false});

  /// Ticked from the start.
  final List<Person> withWhom;
  final DateTime? day;

  /// The one being changed.
  final Meet? was;

  /// The workout it was opened from.
  final Startable? routine;
  final bool now;

  @override
  State<MakePage> createState() => _MakePageState();
}

class _MakePageState extends State<MakePage> {
  late bool _now = widget.now && widget.was == null;
  DateTime? _day;
  TimeOfDay? _time;
  int? _routine;

  /// A ready workout or a friend's, chosen for this one alone: not among the person's own.
  Routine? _other;

  /// Exercises noted while reading such a workout.
  final _noted = <String>{};

  /// The workout of the one being changed, until another is chosen.
  late bool _same = widget.was != null;
  late bool _every = widget.was?.every ?? false;
  late final _picked = <String, Person>{
    for (final p in widget.withWhom) p.id: p,
    for (final p in widget.was?.people ?? const []) p.person.id: p.person,
  };
  var _busy = false;

  DateTime get _today => today();

  @override
  void dispose() {
    // Those that no workout of one's own has by now.
    if (_noted.isNotEmpty) unawaited(store.forgetUnseen(ids: [..._noted]).catchError((Object _) {}));
    super.dispose();
  }

  Routine? _chosen(_Data data) => _other ?? data.routines.byId[_routine ?? data.first];

  Future<_Data> _load() async {
    final routines = await loadRoutines();
    var first = widget.routine == null ? null : await widget.routine!.save();
    var day = widget.day;
    // The next day of my plan, with its workout.
    final week = await viewOverview(_today);
    for (var i = 0; i < 7; i++) {
      final at = daysFrom(_today, 8)[i];
      if (day != null && at != day) continue;
      final sameWeek = weekStart(at) == weekStart(_today);
      final id = sameWeek ? week.days[at.weekday - 1].routineId : week.next[_today.weekday - 1]?.routineId;
      if (id == null || day == null && i == 0) continue;
      first ??= id;
      day ??= at;
      break;
    }
    final friends = <Person>[];
    try {
      String? next;
      for (var page = 0; page < 5; page++) {
        final found = await online!.ask((api) => api.friends(cursor: next));
        friends.addAll(found.items);
        if ((next = found.next) == null) break;
      }
    } on Problem catch (p) {
      // Without internet there is nobody to tick; a code still works later.
      if (p.code != 'offline' && p.code != 'timeout') rethrow;
    }
    // Only friends can be asked: who was trained with may not be one.
    if (widget.was == null && friends.isNotEmpty) {
      _picked.removeWhere((id, _) => !friends.any((f) => f.id == id));
    }
    return (
      routines: routines,
      friends: friends,
      first: first ?? routines.list.firstOrNull?.id,
      day: day ?? DateTime(_today.year, _today.month, _today.day + 1),
    );
  }

  DateTime _start(_Data data) {
    final was = widget.was?.next(DateTime.fromMillisecondsSinceEpoch(live.now()));
    final before = was == null ? null : DateTime.fromMillisecondsSinceEpoch(was);
    final day = _day ?? (before == null ? data.day : DateTime(before.year, before.month, before.day));
    final kept = online!.kept[_timeKept] as int?;
    final time =
        _time ??
        (before != null
            ? TimeOfDay.fromDateTime(before)
            : kept != null
            ? TimeOfDay(hour: kept ~/ 60, minute: kept % 60)
            : const TimeOfDay(hour: 18, minute: 0));
    return DateTime(day.year, day.month, day.day, time.hour, time.minute);
  }

  String _button() {
    if (widget.was != null) return 'Save the change';
    if (_now) return 'Start together';
    final names = [for (final p in _picked.values) firstName(p)];
    return switch (names.length) {
      0 => 'Get a code',
      1 || 2 => 'Ask ${namesOf(names)}',
      final n => 'Ask $n people',
    };
  }

  Future<void> _go(_Data data) async {
    if (_busy) return;
    final routine = _chosen(data);
    final was = widget.was;
    final start = _start(data);
    // A date of hours ago left as it is: the rest of the change is for the service to take.
    final left =
        was != null &&
        _every == was.every &&
        start.millisecondsSinceEpoch == was.next(DateTime.fromMillisecondsSinceEpoch(live.now()));
    if (!_now && !left && !start.isAfter(DateTime.fromMillisecondsSinceEpoch(live.now()))) {
      return showError(context, StateError('That time is over. Pick a later one.'));
    }
    if (routine == null && !_same && (!_now || live.workout == null)) {
      return showError(context, StateError('Choose a workout first.'));
    }
    setState(() => _busy = true);
    await attempt(context, () => _now ? _startNow(routine) : _plan(was, routine, start));
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _startNow(Routine? routine) async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final ask = [..._picked.keys];
    // Asked first, so that a workout is not started for nothing.
    if (!await readyForTeam(context) || !mounted) return;

    beside?.stay();
    if (live.workout == null) {
      // Training needs it among one's own, as "Something else" on Today keeps it.
      final id = routine != _other
          ? routine!.id
          : await store.savedRoutine(routine: routine!) ?? await store.keepRoutine(routine: routine);
      if (!await live.start(id)) return;
      dataChanged.value++;
    }
    if (!mounted) return;
    try {
      await leavingTheOther(context, team!.start);
      for (final id in ask) {
        await team!.invite(id);
      }
    } on Problem catch (p) {
      // The workout runs all the same.
      showNote(messenger, p.sentence);
    }
    navigator.popUntil((r) => r.isFirst);
    showTeamWorkout(navigator);
    // Nobody was ticked: how the others get in, over the workout once it is there.
    if (ask.isEmpty && team!.attached) {
      WidgetsBinding.instance.addPostFrameCallback((_) => openInvite(navigator.overlay!.context));
    }
  }

  Future<void> _plan(Meet? was, Routine? routine, DateTime start) async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final file = !_same && routine != null
        ? jsonDecode(await planFileOf(routine)) as Map<String, dynamic>
        : (await meets!.open(was!)).plan;
    if (file == null) throw Problem('offline');
    await online!.keep(online!.current!, _timeKept, start.hour * 60 + start.minute);
    final removed = [
      for (final p in was?.people ?? <Asked>[])
        if (!_picked.containsKey(p.person.id)) p.person.id,
    ];
    // Day and time as they were: the dates stay, without any that was cancelled.
    final next = was?.next(DateTime.fromMillisecondsSinceEpoch(live.now()));
    final starts = _every && (was?.every ?? false) && start.millisecondsSinceEpoch == next
        ? [for (final at in was!.starts) DateTime.fromMillisecondsSinceEpoch(at)]
        : _every
        ? weeklyFrom(start)
        : [start];
    var sent = Sent.now;
    final id = was?.id ?? newId();
    sent = await meets!.plan(
      was: was,
      id: id,
      file: file,
      title: ((file['routines'] as List).first as Map)['name'] as String,
      starts: starts,
      every: _every,
      people: [..._picked.values],
      remove: removed,
      myName: keptProfile(online!)?.name ?? '',
    );
    if (sent == Sent.later) showNote(messenger, 'Sent when you are back.');
    // With messages the question comes on the page of what was asked.
    if (push == null) unawaited(meets!.askToAlert());
    if (was != null) return navigator.pop();
    await navigator.pushReplacement(MaterialPageRoute<void>(builder: (_) => MeetPage(id)));
  }

  Future<void> _cancel() async {
    final was = widget.was!;
    final at = was.next(DateTime.fromMillisecondsSinceEpoch(live.now()));
    final names = [for (final p in was.people) firstName(p.person)];
    final sure = await confirm(
      context,
      title: 'Cancel ${at == null ? was.title : whenWords(at, _today)}?',
      body: names.isEmpty ? null : '${namesOf(names)} ${names.length == 1 ? 'sees' : 'see'} it.',
      action: 'Cancel it',
    );
    if (!sure || !mounted) return;
    final navigator = Navigator.of(context);
    if (await attempt(context, () => meets!.cancel(was))) navigator.popUntil((r) => r.isFirst);
  }

  Future<void> _pickTime(_Data data) async {
    final found = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_start(data)));
    if (found != null && mounted) setState(() => _time = found);
  }

  Future<void> _pickDate(_Data data) async {
    final found = await showDatePicker(
      context: context,
      initialDate: _start(data).isBefore(_today) ? _today : _start(data),
      firstDate: _today,
      lastDate: DateTime(_today.year + 1, _today.month, _today.day - 1),
      // Larger than this the days of the month are cut off on a narrow phone.
      builder: (context, child) => MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3, child: child!),
    );
    if (found != null && mounted) setState(() => _day = found);
  }

  Future<void> _pickWorkout(_Data data) async {
    final found = await pickWorkout(
      context,
      title: 'Workout',
      about: 'What you will do together.',
      // Theirs are asked for only when one of them is opened.
      friends: [
        for (final f in data.friends)
          if (_picked.containsKey(f.id))
            if (f.handle case final handle?) (name: firstName(f), plans: PersonPlans(handle)),
      ],
    );
    if (found == null || !mounted) return;
    if (found.routine case final own?) {
      return setState(() {
        _routine = own.id;
        _other = null;
        _same = false;
      });
    }
    Routine? read;
    if (!await attempt(context, () async => read = (await found.plan!.open()).routines.single) || !mounted) return;
    setState(() {
      _noted.addAll([for (final e in read!.exercises) e.exerciseId]);
      _other = read;
      _same = false;
    });
  }

  void _tick(Person person) {
    if (!_picked.containsKey(person.id) && _picked.length >= 7) {
      return showError(context, StateError('Up to 8 people, you included.'));
    }
    setState(() => _picked.remove(person.id) == null ? _picked[person.id] = person : null);
  }

  Widget _days(_Data data) {
    final chosen = _start(data);
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final day in daysFrom(_today, 7))
              Semantics(
                button: true,
                selected: day == DateTime(chosen.year, chosen.month, chosen.day),
                label: fullDay(day, _today),
                excludeSemantics: true,
                onTap: () => setState(() => _day = day),
                child: InkWell(
                  onTap: () => setState(() => _day = day),
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 48, minHeight: 64),
                    // Large words would run into the next day.
                    padding: EdgeInsets.symmetric(horizontal: isBigText(context) ? 6 : 0),
                    decoration: ShapeDecoration(
                      color: day == DateTime(chosen.year, chosen.month, chosen.day) ? c.ink : null,
                      shape: const StadiumBorder(),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (final (words, size) in [
                          (day == _today ? 'Today' : weekdayNames[day.weekday - 1].substring(0, 3), 13.0),
                          ('${day.day}', 17.0),
                        ])
                          Text(
                            words,
                            style: AppType.weight(
                              700,
                              size,
                            ).copyWith(color: day == DateTime(chosen.year, chosen.month, chosen.day) ? c.up : c.ink),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: online!.signedIn && !online!.adult
          ? const Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [PageHead(), Say(adultsOnly)])
          : Loader(
              header: const PageHead(),
              load: _load,
              builder: (context, data) {
                final start = _start(data);
                final routine = _chosen(data);
                final people = {..._picked, for (final f in data.friends) f.id: f}.values.toList();
                final dim = TextStyle(color: context.colors.dim);
                final running = _now ? live.workout : null;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const PageHead(),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.only(bottom: 24),
                        children: [
                          const PageTitle('Train together'),
                          if (widget.was == null)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                              // Large words stand one under the other.
                              child: Flex(
                                direction: isBigText(context) ? Axis.vertical : Axis.horizontal,
                                spacing: 8,
                                children: [
                                  for (final (now, words) in const [(false, 'On a day'), (true, 'Now')])
                                    Flexible(
                                      flex: isBigText(context) ? 0 : 1,
                                      child: Semantics(
                                        selected: _now == now,
                                        child: BigButton(
                                          words,
                                          () => setState(() => _now = now),
                                          kind: _now == now ? BigKind.pale : BigKind.second,
                                          height: 48,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          if (!_now) ...[
                            _days(data),
                            ValueRow(
                              'Time',
                              value: timeOfDayText(start.millisecondsSinceEpoch),
                              onTap: () => _pickTime(data),
                            ),
                            ValueRow(
                              'A later date',
                              value: start.difference(_today).inDays >= 7 ? fullDay(start, _today) : null,
                              forward: true,
                              onTap: () => _pickDate(data),
                            ),
                          ],
                          if (_now) const HideWeightsRow(),
                          const SectionTitle('Workout'),
                          ValueRow(
                            running?.name ?? (_same ? widget.was!.title : routine?.name ?? 'Choose a workout'),
                            under: running != null
                                ? running.exercises.any((e) => e.sets.isNotEmpty)
                                      ? 'The workout you are doing'
                                      : 'First add an exercise to your workout.'
                                : _same || routine == null
                                ? null
                                : plural(routine.exercises.length, 'exercise'),
                            forward: running == null,
                            onTap: running != null ? null : () => _pickWorkout(data),
                          ),
                          const SectionTitle('Who'),
                          for (final person in people)
                            _Who(person, chosen: _picked.containsKey(person.id), onTap: () => _tick(person)),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                            child: Text(
                              people.isEmpty
                                  ? 'No friends yet. You both have to follow each other. You get a code to send next.'
                                  : 'Someone else? You get a code to send next.',
                              style: dim,
                            ),
                          ),
                          if (!_now)
                            SwitchRow(
                              // Untouched, a moved date is not what the others are on.
                              'Every ${weekdayNames[(_day == null && _time == null && (widget.was?.every ?? false) ? dayOf(widget.was!.usual ?? start.millisecondsSinceEpoch) : start).weekday - 1]}',
                              under: 'Until you end it',
                              value: _every,
                              onChanged: (on) => setState(() => _every = on),
                            ),
                          if (widget.was != null)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 24),
                                child: TextAction('Cancel the workout', _cancel),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                      child: BigButton(_button(), _busy ? null : () => _go(data)),
                    ),
                  ],
                );
              },
            ),
    ),
  );
}

/// One friend to ask: the whole row ticks.
class _Who extends StatelessWidget {
  const _Who(this.person, {required this.chosen, required this.onTap});
  final Person person;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return MergeSemantics(
      child: Semantics(
        checked: chosen,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 78),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
              child: Row(
                spacing: 14,
                children: [
                  if (!isBigText(context)) ExcludeSemantics(child: pictureOf(person.avatar, person.id, 56)),
                  Expanded(child: Text(person.name, style: AppType.weight(600, 19))),
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: chosen ? c.hot : null,
                      border: chosen ? null : Border.all(color: c.dim, width: 2),
                    ),
                    child: chosen ? Icon(Icons.check, size: 20, color: c.onHot) : null,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
