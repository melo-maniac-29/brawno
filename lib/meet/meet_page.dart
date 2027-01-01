/// One planned workout, seen by who asked and by who is asked: when, who comes, what it does to one's
/// own plan, and what will be done.
library;

import 'package:fit_app/library/how.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/meet/make_page.dart';
import 'package:fit_app/meet/meet.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/platform.dart';
import 'package:fit_app/online/push.dart';

import 'package:fit_app/online/site.dart';
import 'package:fit_app/team/beside.dart';
import 'package:fit_app/team/session.dart';

import 'package:fit_app/team/entry.dart';
import 'package:fit_app/team/wire.dart';
import 'package:fit_app/ui/face.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/rows.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/week/week.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:material_ui/material_ui.dart';

/// The one page for over, full, cancelled and never there, so that it tells nobody anything.
const meetGone = 'This one does not work any more';
const _goneWhy = 'The workout is over, full or cancelled. Ask for a new code.';

/// So long before it, starting asks first.
const _early = Duration(minutes: 30);

DateTime _now() => DateTime.fromMillisecondsSinceEpoch(live.now());

enum _Before { start, change, wait }

/// Asked before every start: whether to hide one's weights, and so long before [at] whether to start
/// at all. Whoever asked may move it instead.
Future<_Before?> _beforeStart(BuildContext context, Meet meet, int at) => openSheet<_Before>(context, (context) {
  final early = at - live.now() > _early.inMilliseconds;
  final mine = meet.hostedBy(meets!.me);
  final names = meet.withMe(meets!.me, at);
  Widget words(Widget child) => Padding(padding: const EdgeInsets.symmetric(horizontal: 24), child: child);
  return SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(0, 24, 0, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        words(
          Semantics(
            header: true,
            child: Text(
              early ? 'It is only ${timeOfDayText(live.now())}' : meet.title,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
        ),
        if (early)
          words(
            Text(
              '${mine ? 'You' : firstName(meet.host)} planned ${timeOfDayText(at)}. If you start now, '
              '${names.isEmpty ? 'others' : namesOf(names)} can join when they come.',
            ),
          ),
        const HideWeightsRow(),
        if (live.workout != null)
          words(Text('Your workout comes with you. Nothing is lost.', style: TextStyle(color: context.colors.dim))),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: BigButton('Start now', () => Navigator.pop(context, _Before.start)),
        ),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 24,
          children: [
            if (early && mine) TextAction('Change the time', () => Navigator.pop(context, _Before.change)),
            TextAction(
              !early
                  ? 'Not now'
                  : mine
                  ? 'Wait'
                  : 'Not yet',
              () => Navigator.pop(context, _Before.wait),
            ),
          ],
        ),
      ],
    ),
  );
});

/// Starts [meet]'s workout at [at] together, or joins it.
Future<void> startMeet(BuildContext context, Meet meet, int at) async {
  final chosen = await _beforeStart(context, meet, at);
  if (!context.mounted) return;
  if (chosen == _Before.change) return openMake(context, was: meet);
  if (chosen != _Before.start) return;
  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  var file = meet.plan;
  try {
    file = (await meets!.open(meet)).plan;
    if (file == null) throw Problem('offline');
    if (!context.mounted) return;
    beside?.stay();
    final workout = file;
    await leavingTheOther(context, () => team!.startPlanned(meet.id, at, workout));
    navigator.popUntil((r) => r.isFirst);
    showTeamWorkout(navigator);
  } on Problem catch (p) {
    final why = p.code == 'not_found' ? 'This one is over.' : p.sentence;
    if (!const ['not_found', 'offline', 'timeout'].contains(p.code) || file == null || !context.mounted) {
      return showNote(messenger, why);
    }
    // Over, full, or no internet: the workout is still there to do.
    final alone = await confirm(
      context,
      title: why,
      body: 'You can still do ${meet.title}.',
      action: 'Start on my own',
      cancel: 'Not now',
      takes: false,
    );
    if (!alone || !context.mounted) return;
    try {
      await team!.startAlone(file);
      navigator.popUntil((r) => r.isFirst);
      showTeamWorkout(navigator);
    } on Object catch (e) {
      if (context.mounted) showError(context, e);
    }
  }
}

/// Shows what one is asked into by the [code] of a link.
Future<void> openMeetCode(BuildContext context, String code) async {
  if (meets == null || team == null) return;
  if (!await readyForTeam(context) || !context.mounted) return;
  final Meet found;
  try {
    found = await meets!.look(code);
  } on Problem catch (p) {
    if (p.code != 'not_found') rethrow;
    throw Problem('bad_plan', message: '$meetGone. Ask for a new code.');
  }
  if (!context.mounted) return;
  await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => MeetPage.looked(found, code: code)));
}

class MeetPage extends StatefulWidget {
  const MeetPage(this.id, {super.key}) : looked = null, code = null;

  /// Asked into by a [code], not yet answered.
  const MeetPage.looked(Meet this.looked, {required String this.code, super.key}) : id = '';

  final String id;
  final Meet? looked;
  final String? code;

  @override
  State<MeetPage> createState() => _MeetPageState();
}

class _MeetPageState extends State<MeetPage> {
  var _busy = false;
  var _asking = false;
  var _gone = false;
  List<String> _names = const [];
  List<String> _ids = const [];
  List<String> _sets = const [];

  String get _id => widget.looked?.id ?? widget.id;
  Meet? get _meet => meets!.byId(_id) ?? widget.looked;

  @override
  void initState() {
    super.initState();
    _read();
    // Who has just asked others: the question of messages, once.
    final meet = _meet;
    if (push?.asked == false && meet != null && meet.hostedBy(meets!.me) && meet.people.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) askForAlerts(context);
      });
    }
  }

  /// The workout itself, once: that also tells whoever asked that it was opened.
  Future<void> _read() async {
    try {
      var full = widget.looked;
      final kept = meets!.byId(_id);
      if (kept != null && !kept.cancelled) full = await meets!.open(kept);
      final file = full?.plan ?? full?.json['plan'] as Map<String, dynamic>?;
      if (file == null) return;
      final routine = TeamRoutine(file);
      final shipped = await exercisesById(routine.ids.where((id) => !routine.own.containsKey(id)));
      if (!mounted) return;
      setState(() {
        _ids = [...routine.ids];
        _names = [
          for (final id in routine.ids)
            routine.own[id]?.name ?? (shipped[id] == null ? 'An exercise' : listName(shipped[id]!)),
        ];
        _sets = [
          for (var i = 0; i < routine.ids.length; i++)
            [
              plural(routine.sets[i], 'set'),
              if (routine.reps[i] case final reps when reps.isNotEmpty) 'of $reps ${reps == '1' ? 'time' : 'times'}',
            ].join(' '),
        ];
      });
    } on Problem catch (p) {
      if (p.code == 'not_found' && mounted) setState(() => _gone = true);
    } on Object catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _once(Future<Sent> Function() job) async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (await job() == Sent.later) showNote(messenger, 'Sent when you are back.');
      if (mounted) setState(() => _asking = false);
    } on Problem catch (p) {
      // What changed meanwhile is said on the page, with what is true now.
      if (p.code != 'changed') showNote(messenger, p.code == 'not_found' ? meetGone : p.sentence);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _answer(Meet meet, bool yes, {int? start}) async {
    final code = widget.code;
    if (code != null && !await readyForTeam(context)) return;
    if (!mounted) return;
    final navigator = Navigator.of(context);
    await _once(() => meets!.answer(meet, yes: yes, start: start, code: meets!.byId(_id) == null ? code : null));
    if (yes && mounted) await askForAlerts(context);
    // A first "no" by a code leaves nothing to show.
    if (!yes && meets!.byId(_id) == null && code != null) navigator.pop();
  }

  Future<void> _cancelDate(Meet meet, int at) async {
    final sure = await confirm(
      context,
      title: 'Cancel only ${whenWords(at, _now())}?',
      body: 'The other dates stay.',
      action: 'Cancel it',
    );
    if (sure) await _once(() => meets!.cancel(meet, start: at));
  }

  /// One date of one's own weekly one, to another day or time before the date after it.
  Future<void> _moveDate(Meet meet, int at) async {
    final following = meet.starts.firstWhere((s) => s > at);
    final was = DateTime.fromMillisecondsSinceEpoch(at);
    final day = await showDatePicker(
      context: context,
      helpText: 'Move only this date',
      initialDate: dayOf(at),
      firstDate: DateTime(_now().year, _now().month, _now().day),
      lastDate: dayOf(following),
      // Larger than this the days of the month are cut off on a narrow phone.
      builder: (context, child) => MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3, child: child!),
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(was));
    if (time == null || !mounted) return;
    final to = DateTime(day.year, day.month, day.day, time.hour, time.minute);
    final moment = to.millisecondsSinceEpoch;
    if (moment == at) return;
    if (!to.isAfter(_now())) return showError(context, StateError('That time is over. Pick a later one.'));
    if (moment >= following) {
      return showError(context, StateError('Pick a time before the next date, ${whenWords(following, _now())}.'));
    }
    final names = [for (final p in meet.people) firstName(p.person)];
    final sure = await confirm(
      context,
      title: 'Move to ${whenWords(moment, _now())}?',
      body: [
        'Only this date moves. The other dates and the answers stay.',
        if (names.isNotEmpty) '${namesOf(names)} ${names.length == 1 ? 'sees' : 'see'} it.',
      ].join(' '),
      action: 'Move it',
      takes: false,
    );
    if (sure) await _once(() => meets!.move(meet, at, to));
  }

  String _theirTime(Meet meet, int at) {
    final offset = meet.hostOffset(at);
    final here = DateTime.fromMillisecondsSinceEpoch(at);
    if (offset == null || meet.hostedBy(meets!.me) || offset == here.timeZoneOffset.inMinutes) return '';
    final there = DateTime.fromMillisecondsSinceEpoch(at, isUtc: true).add(Duration(minutes: offset));
    final time = '${'${there.hour}'.padLeft(2, '0')}:${'${there.minute}'.padLeft(2, '0')}';
    final day = there.day == here.day ? '' : '${weekdayNames[there.weekday - 1]} ';
    return '$day$time for ${firstName(meet.host)}';
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: meets!,
    builder: (context, _) {
      final meet = _meet;
      final at = meet?.next(_now());
      if (_gone || meet == null || meet.cancelled || at == null) {
        return Scaffold(
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const PageHead(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
                  child: Headline(meetGone, AppType.question, header: true),
                ),
                const Nobody(_goneWhy),
              ],
            ),
          ),
        );
      }
      return _page(context, meet, at);
    },
  );

  Widget _page(BuildContext context, Meet meet, int at) {
    final c = context.colors;
    final dim = TextStyle(color: c.dim);
    final me = meets!.me;
    final mine = meet.hostedBy(me);
    final answer = meet.answerOf(me);
    final skipped = answer == 'yes' && !meet.coming(me, at);
    final day = dayOf(at);
    final when = whenWords(at, _now());
    final time = timeOfDayText(at);
    // One date of a weekly one can be elsewhere than the others.
    final usual = meet.every ? meet.usual! : at;
    final regular = '${weekdayNames[dayOf(usual).weekday - 1]} ${timeOfDayText(usual)}';
    final odd = meet.every && regular != '${weekdayNames[day.weekday - 1]} $time';
    final their = _theirTime(meet, at);
    final onDay = day == today() && meet.coming(me, at);
    final asked = !mine && (answer == 'seen' || _asking);
    // Asked again because it was moved: said, with where it was.
    final was = !mine && answer == 'seen' ? meet.was : null;
    final otherDay = was != null && dayOf(was) != day;
    Widget line(String words, {TextStyle? style}) => Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
      child: Text(words, style: style),
    );
    Widget action(String words, VoidCallback onTap) => Align(
      alignment: Alignment.centerLeft,
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 24), child: TextAction(words, onTap)),
    );
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageHead(action: mine ? TextAction('Change', () => openMake(context, was: meet)) : null),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  // What the page itself says is not said twice.
                  if (meets!.notice case final notice? when was == null) ...[
                    line(notice, style: AppType.say),
                    action('OK', meets!.read),
                  ],
                  line(
                    mine
                        ? 'You asked'
                        : was != null
                        ? '${firstName(meet.host)} changed the ${otherDay ? 'day' : 'time'}'
                        : '${meet.host.name} asks you to train',
                    style: AppType.weight(600, 16),
                  ),
                  // Asked: what it is comes first, then when. Otherwise when, large.
                  if (asked) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                      child: Headline(meet.title, AppType.question, header: true),
                    ),
                    line(
                      '${meet.every && !odd ? 'Every ' : ''}${weekdayNames[day.weekday - 1]} at $time',
                      style: AppType.say,
                    ),
                  ] else
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                      child: Semantics(
                        header: true,
                        // As large as it is drawn; with large words no wider than the page.
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            '${meet.every && !odd ? 'Every\n' : ''}${weekdayNames[day.weekday - 1]}\n$time',
                            style: AppType.day,
                          ),
                        ),
                      ),
                    ),
                  line(
                    [
                      meet.every ? 'Next on ${fullDay(day, _now())}' : fullDay(day, _now()),
                      if (their.isNotEmpty) their,
                      if (odd)
                        'Moved, this date only. Otherwise every ${weekdayNames[dayOf(usual).weekday - 1]} at '
                            '${timeOfDayText(usual)}',
                      if (was != null) 'It was ${otherDay ? whenWords(was, _now()) : timeOfDayText(was)}',
                    ].join('. '),
                    style: dim,
                  ),
                  if (meet.every && meet.starts.isNotEmpty)
                    line('Planned up to ${fullDay(dayOf(meet.starts.last), _now())}.', style: dim),
                  if (!asked) ValueRow(meet.title, under: _names.isEmpty ? null : plural(_names.length, 'exercise')),
                  const SectionTitle('Who'),
                  if (meet.people.isEmpty && mine) line('Nobody yet. Send someone the code.', style: dim),
                  for (final (person, said, out) in [
                    if (!mine) (meet.host, 'yes', false),
                    for (final p in meet.people) (p.person, p.answer, p.skipped.contains(at)),
                  ])
                    _who(person, said, out, me),
                  if (mine) ...[
                    if (meet.people.any((p) => p.answer == 'new'))
                      line('They see it when they next open Brawno. Is it soon? Send the link too.', style: dim),
                    if (meet.code case final code?) ...[
                      line('Someone else? They type this code under Friends, Add.', style: dim),
                      BigCode(code),
                      action(
                        'Send the link',
                        () => attempt(
                          context,
                          () => shareText(
                            'Train ${meet.title} with me on Brawno, $when: ${meetLink(code)}\n'
                            'Or type $code under $whereCodesGo.',
                          ),
                        ),
                      ),
                    ],
                  ],
                  if (!mine) ...[
                    for (final other in meets!.on(day))
                      if (other.id != meet.id)
                        line(
                          'You also have ${other.title} with ${namesOf(other.withMe(me, meets!.startOn(other, day)!))} '
                          'at ${timeOfDayText(meets!.startOn(other, day)!)}.',
                        ),
                    _own(day, meet.title),
                  ],
                  if (!mine && !asked) ...[
                    line(
                      skipped
                          ? 'Not this ${weekdayNames[day.weekday - 1]}. The other dates stay.'
                          : answer == 'yes'
                          ? 'You are coming. Your phone reminds you one hour before.'
                          : 'You said you can’t make it.',
                    ),
                    action('Change my answer', () => setState(() => _asking = true)),
                    if (meet.every && answer == 'yes')
                      action(
                        skipped ? 'Coming this one after all' : 'Not this ${weekdayNames[day.weekday - 1]}',
                        () => _answer(meet, skipped, start: at),
                      ),
                  ],
                  // Not the last one: the later dates are counted from it.
                  if (mine && meet.every && at > live.now() && at < meet.starts.last)
                    action('Move only this date', () => _moveDate(meet, at)),
                  if (_names.isNotEmpty) ...[
                    const SectionTitle('What you will do'),
                    for (final (i, name) in _names.indexed)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: PictureRow(
                          name,
                          picture: ExerciseImage(_ids[i], height: PictureRow.round),
                          under: _sets[i],
                        ),
                      ),
                  ],
                  if (mine && meet.every) ...[
                    const SizedBox(height: 24),
                    action('Cancel only this date', () => _cancelDate(meet, at)),
                  ],
                ],
              ),
            ),
            if (asked)
              pageFoot(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    BigButton('I’m in', _busy ? null : () => _answer(meet, true)),
                    QuietAction('Can’t make it', _busy ? null : () => _answer(meet, false), centred: true),
                  ],
                ),
              )
            else if (onDay && team != null)
              pageFoot(BigButton('Start together', () => startMeet(context, meet, at))),
          ],
        ),
      ),
    );
  }

  Widget _who(Person person, String answer, bool skipped, String me) {
    final words = skipped
        ? 'Can’t make it'
        : switch (answer) {
            'yes' => 'Coming',
            'no' => 'Can’t make it',
            'new' => 'Has not seen it yet',
            _ => 'No answer yet',
          };
    final name = person.id == me ? 'You' : person.name;
    // Whoever reads this has seen it.
    final said = person.id == me && answer == 'new' ? 'No answer yet' : words;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
        child: Row(
          spacing: 14,
          children: [
            if (!isBigText(context)) ExcludeSemantics(child: pictureOf(person.avatar, person.id, PictureRow.round)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: AppType.weight(600, 19)),
                  Text(said, style: AppType.small.copyWith(color: context.colors.dim)),
                ],
              ),
            ),
            if (answer == 'yes' && !skipped) const ExcludeSemantics(child: Glyph(Glyphs.check, size: 20)),
          ],
        ),
      ),
    );
  }

  /// What happens to my own plan that day.
  Widget _own(DateTime day, String title) => FutureBuilder(
    future: viewWeek(day).then((week) async => (await loadRoutines()).byId[week[day.weekday - 1].routineId]?.name),
    builder: (context, found) => found.data == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
            child: Text(
              'Your week has ${found.data} that day. It stays in your week; only this '
              '${weekdayNames[day.weekday - 1]} shows $title.',
              style: TextStyle(color: context.colors.dim),
            ),
          ),
  );
}
