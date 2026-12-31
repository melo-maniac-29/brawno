/// A profile: a picture, who it is, what they chose to show of their training, their links and plans.
library;

import 'dart:async';
import 'dart:convert';

import 'package:fit_app/meet/make_page.dart';
import 'package:fit_app/coach/coach.dart';
import 'package:fit_app/coach/my_trainer_page.dart';
import 'package:fit_app/online/actions.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/graphs.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/platform.dart';
import 'package:fit_app/online/profile_page.dart' show refreshAccount;
import 'package:fit_app/online/published.dart';
import 'package:fit_app/online/shown.dart';
import 'package:fit_app/online/site.dart';
import 'package:fit_app/online/sign_in.dart';
import 'package:fit_app/plans/paged_plans.dart';
import 'package:fit_app/plans/plan_row.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/progress/year.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' show Exercise;
import 'package:fit_app/team/session.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/face.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

/// Someone's listed plans, as a list of plans.
class PersonPlans implements Plans {
  PersonPlans(this.handle);
  final String handle;
  late final _cards = Cards(online!);

  @override
  Future<PlanResults> find(PlanFilter filter, {String? after, int limit = 20}) async {
    final page = await online!.ask((api) => api.profilePlans(handle, cursor: after));
    // Asked for single workouts, weeks are left out: the service has no such filter here.
    final cards = await _cards.of(page.items);
    return (
      plans: [
        for (final c in cards)
          if (!filter.oneDay || c.oneDay) c,
      ],
      next: page.next,
    );
  }
}

/// How many profiles seen are kept for without internet.
const _keptProfiles = 8;

/// Keeps a profile as last seen by the account signed in, or forgets it where [profile] is null.
Future<void> _remember(SignIn? by, String handle, Profile? profile, DateTime now) async {
  if (by == null) return;
  final seen = [
    for (final one in (online!.kept['seen'] as List?) ?? const [])
      if ((one as Map)['handle'] != handle) one,
    if (profile != null) {'handle': handle, 'at': now.millisecondsSinceEpoch, 'profile': profile.json},
  ];
  await online!.keep(by, 'seen', seen.length > _keptProfiles ? seen.sublist(seen.length - _keptProfiles) : seen);
}

({Profile profile, int at})? _remembered(String handle) {
  for (final one in (online!.kept['seen'] as List?) ?? const []) {
    if ((one as Map)['handle'] != handle) continue;
    final json = (jsonDecode(jsonEncode(one['profile'])) as Map).cast<String, dynamic>();
    return (profile: Profile.fromJson(json), at: one['at'] as int);
  }
  return null;
}

/// What the graphs of a profile have to draw at one moment.
typedef Graphs = ({YearMarksData? year, ({Data data, Exercise exercise})? lift, Data? week});

/// What of these three is there to show at [now].
Future<Graphs> graphsOf(Data? year, Data? lift, Data? week, DateTime now) async {
  final thisWeek = week != null && week['of'] == _date(weekStart(now)) ? week : null;
  Exercise? exercise;
  if (lift != null && liftKept(lift, now)) {
    try {
      exercise = await store.exercise(id: lift['exercise'] as String);
    } on Object {
      // Of a newer app, which knows more exercises.
    }
  }
  return (
    year: year == null ? null : yearSeen(year, thisWeek, now),
    lift: exercise == null ? null : (data: lift!, exercise: exercise),
    week: thisWeek != null && WeekGraph.has(thisWeek) ? thisWeek : null,
  );
}

String _date(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

/// [profile] is null where there is nothing to see: not there, blocked or under 18, all alike.
/// [at] is when what is shown was seen, if not just now.
typedef _Person = ({Profile? profile, bool follows, Graphs? graphs, int? at});

class PersonPage extends StatefulWidget {
  const PersonPage(this.handle, {super.key, this.now = DateTime.now});
  final String handle;
  final DateTime Function() now;

  @override
  State<PersonPage> createState() => _PersonPageState();
}

class _PersonPageState extends State<PersonPage> {
  late final _plans = PersonPlans(widget.handle);
  var _busy = false;

  /// Also counts a follow or unfollow that still waits to be sent.
  Future<_Person> _load() async {
    final now = widget.now();
    final by = online!.current;
    Profile? profile;
    int? at;
    try {
      profile = await online!.ask((api) => api.profile(widget.handle));
      await _remember(by, widget.handle, profile, now);
    } on Problem catch (p) {
      if (p.code == 'not_found') {
        await _remember(by, widget.handle, null, now);
        return (profile: null, follows: false, graphs: null, at: null);
      }
      final kept = p.code == 'offline' && identical(by, online!.current) ? _remembered(widget.handle) : null;
      if (kept == null) rethrow;
      (profile, at) = (kept.profile, kept.at);
    }
    final found = profile!;
    var follows = found.follows;
    for (final change in await online!.waiting()) {
      if (change.failed == null && change.path == '/v1/follows/${found.id}') follows = change.method == 'PUT';
    }
    return (profile: found, follows: follows, graphs: await graphsOf(found.year, found.lift, found.week, now), at: at);
  }

  var _asked = 0;

  Future<void> _follow(Profile profile, bool follows) async {
    if (_busy) return;
    _busy = true;
    try {
      if (!await ensureSignedIn(context, 'Sign in to follow ${profile.name}.') || !mounted) return;
      if (follows) {
        final sure = await confirm(
          context,
          title: 'Stop following ${profile.name}?',
          body: 'You can no longer plan workouts together.',
          action: 'Stop following',
          cancel: 'Keep following',
        );
        if (!sure || !mounted) return;
      }
      await send(
        context,
        '${follows ? 'Unfollow' : 'Follow'} ${profile.name}',
        follows ? 'DELETE' : 'PUT',
        '/v1/follows/${profile.id}',
      );
      unawaited(refreshAccount(online!, widget.now()));
      if (mounted) setState(() => _asked++);
    } finally {
      _busy = false;
    }
  }

  Future<void> _removeFollower(Profile profile) async {
    final sure = await confirm(
      context,
      title: 'Remove ${profile.name} from your followers?',
      body: 'They can follow you again. To stop that, block them.',
      action: 'Remove',
      cancel: 'Keep',
    );
    if (!sure || !mounted) return;
    await removeFollower(context, id: profile.id, name: profile.name);
    if (mounted) setState(() => _asked++);
  }

  Future<void> _more(Profile profile, bool friend) async {
    final chosen = await chooseOption<String>(
      context,
      title: profile.name,
      options: [
        if (profile.handle != null) ('send', null, 'Send this profile', null),
        if (friend) ('stop', null, 'Stop following', null),
        if (profile.followsMe) ('remove', null, 'Remove from my followers', null),
        ('report', null, 'Report', null),
        ('block', null, 'Block ${profile.name}', null),
      ],
    );
    if (chosen == null || !mounted) return;
    switch (chosen) {
      case 'send':
        await attempt(context, () => shareText(profileLink(profile.handle!)));
      case 'remove':
        await _removeFollower(profile);
      case 'stop':
        await _follow(profile, true);
      case 'report':
        await report(context, plan: false, id: profile.id, name: profile.name);
      default:
        if (await block(context, id: profile.id, name: profile.name) && mounted) {
          await _remember(online!.current, widget.handle, null, widget.now());
          if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
        }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Loader(
        header: const PageHead(),
        of: _asked,
        load: _load,
        builder: (context, data) {
          final (:profile, :follows, :graphs, :at) = data;
          if (profile == null) return const NotHere();
          final mine = profile.id == online!.accountId;
          final friend = follows && profile.followsMe;
          final trainer = coaching?.mine?.trainerId == profile.id;
          Widget? button;
          if (mine) {
            button = null;
          } else if (trainer) {
            button = BigButton(
              'My trainer',
              () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const MyTrainerPage())),
            );
          } else if (friend && team != null) {
            button = BigButton(
              'Plan a workout together',
              () => openMake(
                context,
                withWhom: [Person(id: profile.id, handle: profile.handle, name: profile.name, avatar: profile.avatar)],
              ),
            );
          } else if (follows) {
            button = BigButton('Following', () => _follow(profile, true), kind: BigKind.second);
          } else {
            button = BigButton('Follow', () => _follow(profile, false));
          }
          // Said before, not after: training together takes both.
          final both = mine || trainer || friend || team == null || !online!.adult
              ? null
              : follows
              ? 'Once they follow you too, you can plan a workout together, and see here what they show only to friends.'
              : profile.followsMe
              ? 'Follow them back to plan a workout together, and to see what they show only to friends.'
              : 'When you both follow each other, you can plan a workout together, and see here what they show only to '
                    'friends.';
          final connection = friend
              ? 'You follow each other'
              : follows
              ? 'You follow them'
              : profile.followsMe
              ? 'Follows you'
              : null;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHead(
                action: mine
                    ? null
                    : IconButton(
                        tooltip: 'More',
                        icon: const Icon(Icons.more_horiz),
                        onPressed: () => _more(profile, friend),
                      ),
              ),
              Expanded(
                child: PagedPlans(
                  source: _plans,
                  filter: planFilter(),
                  heading: 'Plans by ${profile.name}',
                  leading: [
                    ...profileParts(
                      profile,
                      graphs!,
                      widget.now(),
                      connection: connection,
                      since: at == null ? null : sinceWords(at, widget.now()),
                    ),
                    if (both != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
                        child: Text(both, style: AppType.say),
                      ),
                  ],
                  row: (plan) => PlanRow(plan, byline: false),
                ),
              ),
              if (button != null) Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 16), child: button),
            ],
          );
        },
      ),
    ),
  );
}

/// "This is from Tuesday.", for what was seen when there was internet.
String sinceWords(int at, DateTime now) {
  final day = dayOf(at);
  final ago = DateTime.utc(now.year, now.month, now.day).difference(DateTime.utc(day.year, day.month, day.day)).inDays;
  return switch (ago) {
    0 => 'This is from today.',
    1 => 'This is from yesterday.',
    < 7 => 'This is from ${weekdayNames[day.weekday - 1]}.',
    _ => 'This is from ${day.day} ${monthName(day, now)}.',
  };
}

/// From the top of a profile down to its plans, in one order for everyone. A part that is not shown is
/// not there. With no graph at all, the picture and the name are large, like a title page.
List<Widget> profileParts(
  Profile profile,
  Graphs graphs,
  DateTime now, {
  String? connection,
  String? since,
  bool paleYear = false,
}) {
  final (:year, :lift, :week) = graphs;
  final bare = year == null && lift == null && week == null;
  return [
    ProfileHead(profile, connection: connection, since: since, large: bare || paleYear),
    if (year != null) YearGraph(year, now, pale: paleYear),
    if (lift != null) LiftGraph(lift.data, lift.exercise, now),
    if (week != null) WeekGraph(week, now),
    if (profile.links.isNotEmpty) ...[const SizedBox(height: 16), ProfileLinks(profile.links)],
  ];
}

/// Not there, blocked or under 18, all alike.
class NotHere extends StatelessWidget {
  const NotHere({super.key});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const PageHead(),
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
          child: Headline('This profile is not here', AppType.question, header: true),
        ),
      ),
    ],
  );
}

/// The first letters of a name in a square, where a picture would be.
class Initials extends StatelessWidget {
  const Initials(this.name, {super.key, this.size = 72});
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final letters = name.split(' ').where((w) => w.isNotEmpty).take(2);
    final c = context.colors;
    // The same one for a name every time.
    final (fill, words) = [
      (c.hot, c.onHot),
      (Skies.day.inner, c.onHot),
      (c.ink, c.bg),
    ][name.codeUnits.fold(0, (sum, unit) => sum + unit) % 3];
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
        child: Text(
          letters.map((w) => w.characters.first.toUpperCase()).join(),
          textScaler: TextScaler.noScaling,
          style: (size < 72 ? text.titleSmall : text.headlineMedium)!.copyWith(color: words),
        ),
      ),
    );
  }
}

/// The picture of a person at [size]: their avatar, or their letters.
Widget pictureOf(String avatar, String name, double size) =>
    avatar.isEmpty ? Initials(name, size: size) : FacePicture(avatar, size: size);

/// Picture, handle and town, how we are connected, name and line. Read aloud as name, handle, town,
/// connection, line.
class ProfileHead extends StatelessWidget {
  const ProfileHead(this.profile, {super.key, this.connection, this.since, this.large = false});
  final Profile profile;
  final String? connection, since;

  /// Where there is no graph: the picture at 144 and the name one word on a line.
  final bool large;

  @override
  Widget build(BuildContext context) {
    final dim = TextStyle(color: context.colors.dim);
    Widget read(double order, Widget child) => Semantics(sortKey: OrdinalSortKey(order), child: child);
    final who = [
      if (profile.handle case final handle?) ['@$handle', if (profile.town.isNotEmpty) profile.town].join(', '),
      if (profile.handle == null && profile.town.isNotEmpty) profile.town,
      ?connection,
    ];
    final about = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [for (final line in who) Text(line, style: dim)],
    );
    final name = Headline(
      large ? profile.name.split(' ').join('\n') : profile.name,
      AppType.question.copyWith(fontSize: large ? 68 : 46),
      header: true,
      semanticsLabel: profile.name,
    );
    final said = profile.line.isEmpty ? null : Text(profile.line, style: large ? AppType.say : AppType.text);
    final picture = pictureOf(profile.avatar, profile.name, large ? 144 : 88);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
      child: Semantics(
        explicitChildNodes: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: large
              ? [
                  Align(alignment: Alignment.centerLeft, child: picture),
                  const SizedBox(height: 14),
                  read(0, name),
                  if (said != null) ...[const SizedBox(height: 8), read(2, said)],
                  const SizedBox(height: 8),
                  read(1, about),
                  if (since != null) read(3, Text(since!, style: dim)),
                ]
              : [
                  // Large text needs the whole width.
                  if (isBigText(context)) ...[
                    Align(alignment: Alignment.centerLeft, child: picture),
                    const SizedBox(height: 8),
                    read(1, about),
                  ] else
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      spacing: 16,
                      children: [
                        picture,
                        Expanded(child: read(1, about)),
                      ],
                    ),
                  const SizedBox(height: 14),
                  read(0, name),
                  if (since != null) Text(since!, style: dim),
                  if (said != null) ...[const SizedBox(height: 8), read(2, said)],
                ],
        ),
      ),
    );
  }
}

/// Links, each shown by its real address: a name of its own could pass for another site.
class ProfileLinks extends StatelessWidget {
  const ProfileLinks(this.links, {super.key});
  final List<String> links;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final url in links)
          TextAction(url.replaceFirst('https://', ''), () => attempt(context, () => openLink(url)), icon: Icons.link),
      ],
    ),
  );
}
