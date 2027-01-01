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
  const PersonPage(this.handle, {super.key, this.code, this.now = DateTime.now});
  final String handle;

  /// The friend code read with their link, if any: sent with the follow, which makes both friends at once.
  final String? code;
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
      final asks = online!.adult ? 'add ${profile.name} as a friend' : 'follow ${profile.name}';
      if (!await ensureSignedIn(context, 'Sign in to $asks.') || !mounted) return;
      // Under 18 one follows, to use plans. From 18 there is one tie: friends, asked for and accepted.
      final young = !online!.adult;
      final friend = follows && profile.followsMe;
      if (follows) {
        final sure = await confirm(
          context,
          title: young
              ? 'Stop following ${profile.name}?'
              : friend
              ? 'No longer friends with ${profile.name}?'
              : 'Take back what you asked ${profile.name}?',
          body: young
              ? null
              : friend
              ? 'You can no longer plan workouts together, or see what each shows only to friends.'
              : 'You can ask again later.',
          action: young
              ? 'Stop following'
              : friend
              ? 'Remove friend'
              : 'Take back',
          cancel: young
              ? 'Keep following'
              : friend
              ? 'Stay friends'
              : 'Keep asking',
        );
        if (!sure || !mounted) return;
      }
      final sent = await send(
        context,
        young
            ? '${follows ? 'Unfollow' : 'Follow'} ${profile.name}'
            : follows
            ? '${friend ? 'Remove' : 'Take back asking'} ${profile.name}'
            : '${profile.followsMe ? 'Accept' : 'Add'} ${profile.name}',
        follows ? 'DELETE' : 'PUT',
        '/v1/follows/${profile.id}',
        body: follows || widget.code == null ? null : {'code': widget.code},
      );
      // Friends are one tie: ended by one, it is gone for both, and the other is not left asking.
      if (sent && follows && profile.followsMe && mounted) {
        await send(context, 'Remove ${profile.name}', 'DELETE', '/v1/followers/${profile.id}');
      }
      unawaited(refreshAccount(online!, widget.now()));
      if (mounted) setState(() => _asked++);
    } finally {
      _busy = false;
    }
  }

  Future<void> _removeFollower(Profile profile) async {
    final sure = await confirm(
      context,
      title: 'Say no to ${profile.name}?',
      body: 'They are not told, and can ask again. To stop that, block them.',
      action: 'Say no',
      cancel: 'Not now',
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
        if (friend) ('stop', null, 'Remove friend', null),
        if (profile.followsMe && !friend) ('remove', null, 'Say no', null),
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
          final young = !online!.adult;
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
          } else if (friend) {
            // Friends: nothing large to do. Removing is behind the three dots.
            button = null;
          } else if (follows) {
            // Tapped, it asks whether to take it back.
            button = BigButton(young ? 'Following' : 'Asked', () => _follow(profile, true), kind: BigKind.second);
          } else {
            button = BigButton(
              young
                  ? 'Follow'
                  : profile.followsMe
                  ? 'Accept'
                  : 'Add friend',
              () => _follow(profile, false),
            );
          }
          // Said before, not after: training together takes both.
          final both = mine || trainer || friend || team == null || !online!.adult
              ? null
              : follows
              ? 'When they accept, you can plan a workout together, and see here what they show only to friends.'
              : profile.followsMe
              ? 'Accept to plan a workout together, and to see what they show only to friends.'
              : 'As friends you can plan a workout together, and see here what they show only to friends.';
          final connection = friend
              ? 'Friends'
              : follows
              ? (young ? 'You follow them' : 'You asked')
              : profile.followsMe
              ? 'Wants to be friends'
              : null;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHead(
                action: mine
                    ? null
                    : IconButton(
                        tooltip: 'More',
                        icon: const Glyph(Glyphs.more),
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
                      under: [
                        if (button != null) Padding(padding: const EdgeInsets.fromLTRB(24, 0, 24, 24), child: button),
                        if (both != null)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                            child: Text(both, style: AppType.small.copyWith(color: context.colors.dim)),
                          ),
                      ],
                    ),
                  ],
                  row: (plan) => PlanRow(plan, byline: false),
                ),
              ),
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

/// From the top of a profile down to its plans, in the order of one's own page: [under] the head, then
/// the parts. A part that is not shown is not there.
List<Widget> profileParts(
  Profile profile,
  Graphs graphs,
  DateTime now, {
  String? connection,
  String? since,
  List<Widget> under = const [],
}) {
  final (:year, :lift, :week) = graphs;
  return [
    ProfileHead(profile, connection: connection, since: since),
    ...under,
    if (week != null) ProfilePart('This week', children: [WeekGraph(week, now)]),
    if (year != null) ProfilePart('The year', children: [YearGraph(year, now)]),
    if (lift != null) ProfilePart('One lift', children: [LiftGraph(lift.data, lift.exercise, now)]),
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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Headline('This profile is not here', AppType.question, header: true),
              Text(
                'The link may be wrong, or it is not open to you.',
                style: AppType.say.copyWith(color: context.colors.dim),
              ),
              if (ModalRoute.canPopOf(context) ?? false) ...[
                const SizedBox(height: 12),
                BigButton('Go back', () => Navigator.pop(context)),
              ],
            ],
          ),
        ),
      ),
    ],
  );
}

/// Name, their line, then handle, town and how we are connected; the face at the right. Read aloud as
/// name, handle, town, connection, line.
class ProfileHead extends StatelessWidget {
  const ProfileHead(this.profile, {super.key, this.connection, this.since});
  final Profile profile;
  final String? connection, since;

  @override
  Widget build(BuildContext context) {
    final dim = AppType.small.copyWith(color: context.colors.dim);
    final big = isBigText(context);
    Widget read(double order, Widget child) => Semantics(sortKey: OrdinalSortKey(order), child: child);
    final who = [
      if (profile.handle case final handle?) '@$handle',
      if (profile.town.isNotEmpty) profile.town,
      ?connection,
    ].join(' \u00b7 ');
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        read(0, Headline(profile.name, AppType.question, header: true)),
        if (profile.line.isNotEmpty) ...[const SizedBox(height: 8), read(2, Text(profile.line, style: AppType.text))],
        if (who.isNotEmpty) ...[SizedBox(height: profile.line.isEmpty ? 8 : 2), read(1, Text(who, style: dim))],
        if (since != null) read(3, Text(since!, style: dim)),
      ],
    );
    final picture = Semantics(
      label: '${profile.name}’s picture',
      image: true,
      child: pictureOf(profile.avatar, profile.id, big ? 64 : 76),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
      child: Semantics(
        explicitChildNodes: true,
        // Large text needs the whole width.
        child: big
            ? Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: [picture, words])
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 16,
                children: [
                  Expanded(child: words),
                  picture,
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
          TextAction(url.replaceFirst('https://', ''), () => attempt(context, () => openLink(url)), icon: Glyphs.link),
      ],
    ),
  );
}
