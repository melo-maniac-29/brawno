/// Your own profile, as others see it; and your account.
library;

import 'dart:async';
import 'dart:convert';

import 'package:fit_app/coach/coach.dart';
import 'package:fit_app/online/add_page.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/edit_profile_page.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/people_page.dart';
import 'package:fit_app/online/person_page.dart';
import 'package:fit_app/online/published.dart';
import 'package:fit_app/online/see_page.dart';
import 'package:fit_app/online/shown.dart';
import 'package:fit_app/plans/paged_plans.dart';
import 'package:fit_app/plans/plan_row.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' show Outgoing;
import 'package:fit_app/team/session.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// Your published plans, as a list of plans.
class _MyPlans implements Plans {
  late final _cards = Cards(online!);

  @override
  Future<PlanResults> find(PlanFilter filter, {String? after, int limit = 20}) async {
    final page = await online!.ask((api) => api.myPlans(cursor: after));
    return (plans: await _cards.of(page.items), next: page.next);
  }
}

/// What You shows of the account without waiting for the service: who one is, as last heard.
Profile? keptProfile(Online online) => switch (online.kept['me']) {
  final Map<dynamic, dynamic> json => Profile.fromJson((jsonDecode(jsonEncode(json)) as Map).cast<String, dynamic>()),
  _ => null,
};

Future<Me> _askMe(Online online) async {
  final by = online.current!;
  final answer = await online.act(by, 'GET', '/v1/me');
  await online.keep(by, 'me', answer);
  await online.keep(by, 'meAt', DateTime.now().millisecondsSinceEpoch);
  return Me.fromJson(answer);
}

/// What the app asks of the account when it opens: who one is, and what
/// is to be sent of the graphs. Never throws.
Future<void> refreshAccount(Online online, DateTime now) async {
  if (!online.signedIn) return;
  try {
    await _askMe(online);
    online.changed();
  } on Problem {
    // What was last heard stays.
  }
  await refreshShown(online, now);
}

/// What the page has: [me] is null when the service could not be asked and nothing was kept.
typedef _Data = ({Me? me, String? problem, Graphs? graphs, Shown? shown, int? at});

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key, this.now = DateTime.now});
  final DateTime Function() now;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  var _plans = _MyPlans();
  var _asked = 0;

  void _again() => setState(() {
    _plans = _MyPlans();
    _asked++;
  });

  Future<_Data> _load() async {
    final now = widget.now();
    Me? me;
    String? problem;
    int? at;
    try {
      me = await _askMe(online!);
    } on Problem catch (p) {
      final kept = keptProfile(online!);
      if (p.code != 'offline' || kept == null) {
        problem = p.sentence;
      } else {
        me = Me(profile: kept, adult: online!.adult);
        at = online!.kept['meAt'] as int?;
      }
    }
    if (me == null || !me.adult) return (me: me, problem: problem, graphs: null, shown: null, at: at);
    Shown? shown;
    try {
      shown = await loadShown(online!);
    } on Problem {
      // A service that does not know this yet: nothing is shown as saved.
    }
    Graphs? graphs;
    if (shown != null) {
      // Worked out here as it is sent; what only another phone knows is drawn as that one sent it.
      final own = await ownGraphs(
        now,
        exercise: shown.data[Graph.lift]?['exercise'] as String? ?? chosenExercise(online!),
      );
      // Until this phone's training may be shown, others see what was there.
      final theirs = mustAgree(online!);
      Data? of(Graph g) => shown!.of(g) == Audience.nobody ? null : (theirs ? null : own[g]) ?? shown.data[g];
      // Before anything is said, the year is shown to its owner alone.
      final year = shown.answered ? of(Graph.year) : own[Graph.year];
      graphs = await graphsOf(year, of(Graph.lift), of(Graph.week), now);
    }
    return (me: me, problem: problem, graphs: graphs, shown: shown, at: at);
  }

  Future<void> _open(Widget page) async {
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));
    if (mounted) _again();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Loader(
        header: const PageHead(),
        of: _asked,
        load: _load,
        builder: (context, data) {
          final (:me, :problem, :graphs, :shown, :at) = data;
          if (!online!.signedIn) return const NotHere();
          if (me != null && !me.adult) return const _FromEighteen();
          // The first profile: nothing to look at yet.
          if (me != null && me.profile.name.isEmpty) {
            return EditProfileForm(me.profile, first: true, onSaved: _again);
          }
          final dim = TextStyle(color: context.colors.dim);
          final nothing = graphs == null || graphs.year == null && graphs.lift == null && graphs.week == null;
          final prompt = shown != null && !shown.answered && graphs?.year != null;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHead(
                action: me == null ? null : QuietAction('Edit profile', () => _open(EditProfilePage(me.profile))),
              ),
              Expanded(
                child: me == null
                    ? Align(alignment: Alignment.topLeft, child: ErrorNote(problem!, _again))
                    : PagedPlans(
                        key: ValueKey(_asked),
                        source: _plans,
                        filter: planFilter(),
                        heading: 'Plans by ${me.profile.name}',
                        leading: [
                          ...profileParts(
                            me.profile,
                            graphs ?? (year: null, lift: null, week: null),
                            widget.now(),
                            since: at == null ? null : sinceWords(at, widget.now()),
                            paleYear: prompt,
                          ),
                          // What others find here, while there is nothing to look at.
                          if (nothing)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
                              child: Text(
                                'Anyone can see your name, username, picture and what you add to your profile. Your '
                                'training stays hidden unless you choose to show it.',
                                style: AppType.say,
                              ),
                            ),
                          if (prompt)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Only you see this.', style: dim),
                                  QuietAction('Show it to friends', () => _open(SeePage(now: widget.now))),
                                ],
                              ),
                            ),
                          if (nothing) const SizedBox(height: 8),
                        ],
                        row: (plan) => PlanRow(plan, byline: false),
                      ),
              ),
              if (me?.profile.handle != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: BigButton('Show my code', () => _open(const AddPage())),
                ),
            ],
          );
        },
      ),
    ),
  );
}

/// Under 18 nobody else sees a profile, so there is none to make.
class _FromEighteen extends StatelessWidget {
  const _FromEighteen();

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const PageHead(),
      Expanded(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
          children: [
            Headline('Profiles are for 18 and over', AppType.question, header: true),
            const SizedBox(height: 16),
            Text('Until then nobody can find you here, and nothing about you is shown.', style: AppType.say),
            const SizedBox(height: 12),
            Text('You can follow people and use their plans.', style: TextStyle(color: context.colors.dim)),
          ],
        ),
      ),
    ],
  );
}

/// What signing out costs, said before it.
const _againNote = 'To train again you then sign in again, with internet. Your workouts stay on this phone.';

/// Signing out, and deleting the account.
class AccountPage extends StatefulWidget {
  const AccountPage({super.key});

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  var _busy = false;

  /// How many are blocked; null where the service does not say.
  int? _blocked;

  @override
  void initState() {
    super.initState();
    _count();
  }

  Future<void> _count() async {
    try {
      // A number is not asked for ahead of what waits to be sent.
      if ((await online!.waiting()).any((c) => c.failed == null)) return;
      final counts = await online!.ask((api) => api.counts());
      if (mounted) setState(() => _blocked = counts.blocked);
    } on Problem {
      // The row has no number.
    }
  }

  Future<void> _openBlocked() async {
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PeopleList(PeopleKind.blocked)));
    await _count();
  }

  Future<List<Outgoing>> _unsent() async => [...(await online!.waiting()).where((c) => c.failed == null)];

  /// That someone can still read, when they can: the end of coaching, or a choice to show less, has
  /// not reached the service.
  Future<bool> _leaveSeen(Outgoing? end, Set<String> less, int others) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const Text('Sign out?'),
          content: Text(
            [
              if (end != null)
                '${end.label.substring(endLabel.length)} can still see your training, because ending has not been sent.',
              if (less.isNotEmpty)
                'People can still see ${_stillSeen(less)} as before, because your choice to show less has not been sent.',
              online!.whyNotEnded(),
              if (others > 0) '\n\nOther changes that have not been sent are thrown away too.',
              '\n\n$_againNote',
            ].join(' '),
          ),
          actionsOverflowButtonSpacing: 8,
          actions: [
            TextAction('Sign out anyway', () => Navigator.pop(context, true)),
            const SizedBox(width: 16),
            PillButton('Stay signed in', () => Navigator.pop(context, false)),
          ],
        ),
      ) ??
      false;

  /// What the changes that wait take away, in words.
  String _stillSeen(Set<String> less) {
    const named = {
      'year': 'your year',
      'lift': 'your exercise over time',
      'week': 'your week',
      'may_name': 'your name on friends’ pictures',
    };
    final words = [
      for (final MapEntry(:key, :value) in named.entries)
        if (less.contains(key)) value,
    ];
    return words.length < 2 ? words.join() : '${words.sublist(0, words.length - 1).join(', ')} and ${words.last}';
  }

  /// Asks first, when something would be lost.
  Future<void> _leave(Future<void> Function() act, {bool ask = true}) async {
    if (_busy) return;
    _busy = true;
    try {
      var waiting = await _unsent();
      Outgoing? end() => waiting.where((c) => c.label.startsWith(endLabel)).firstOrNull;
      Set<String> less() => waitingShown(online!).less;
      // What gives and waits counts as one change, and so does what takes away.
      int choices() => (less().isEmpty ? 0 : 1) + (waitingShown(online!).more.isEmpty ? 0 : 1);
      // Deleting the account ends both too. Otherwise they are tried once more before they are lost.
      if (ask && (end() != null || less().isNotEmpty)) {
        await online!.flush();
        waiting = await _unsent();
      }
      final unsent = waiting.length + choices();
      if (!mounted || !online!.signedIn) return;
      if (ask && (end() != null || less().isNotEmpty)) {
        final others = unsent - (less().isEmpty ? 0 : 1) - (end() == null ? 0 : 1);
        if (!await _leaveSeen(end(), less(), others) || !mounted) return;
      } else if (ask) {
        final sure = await confirm(
          context,
          title: 'Sign out?',
          body: switch (unsent) {
            0 => _againNote,
            1 => 'One change has not been sent. Signing out throws it away. $_againNote',
            _ => '$unsent changes have not been sent. Signing out throws them away. $_againNote',
          },
          action: 'Sign out',
          cancel: 'Stay signed in',
        );
        if (!sure || !mounted) return;
      }
      final navigator = Navigator.of(context);
      final account = online!.accountId!, messenger = ScaffoldMessenger.of(context);
      if (!await attempt(context, act)) return;
      // Having left, there is nothing behind this page: the sign-in page stands where the tabs were.
      online!.locked ? navigator.popUntil((route) => route.isFirst) : navigator.pop();
      if (act == online!.signOut && (team?.owes(account) ?? false)) showNote(messenger, leftAtSignOut);
    } finally {
      _busy = false;
    }
  }

  Future<void> _delete() async {
    final sure = await confirm(
      context,
      title: 'Delete your account?',
      body:
          'Your profile, the plans you shared, and whom you follow and block are deleted for good. What your '
          'trainer has of yours is deleted from their phone when it is next connected. Plans other people saved '
          'stay on their phones. Your workouts stay on this one. To train again you sign in again, with internet.',
      action: 'Delete',
      cancel: 'Keep it',
    );
    if (sure && mounted) await _leave(online!.deleteAccount, ask: false);
  }

  Widget _change(Outgoing change, TextStyle dim) => Ruled(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(change.label),
        if (change.failed case final reason?)
          Text(reason)
        else
          Text('Waiting to be sent. ${online!.whyWaiting(DateTime.now())}', style: dim),
        TextAction('Remove', () => online!.dismiss(change), semanticLabel: 'Remove ${change.label}'),
      ],
    ),
  );

  /// The choices of what people see that wait: what takes away cannot be taken back.
  List<Widget> _chosen(TextStyle dim) {
    final (:less, :more) = waitingShown(online!);
    Widget row(String label, {bool removable = false}) => Ruled(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label),
          Text('Waiting to be sent. ${online!.whyWaiting(DateTime.now())}', style: dim),
          if (removable) TextAction('Remove', () => forgetShown(online!), semanticLabel: 'Remove $label'),
        ],
      ),
    );
    return [if (less.isNotEmpty) row(lessShownLabel), if (more.isNotEmpty) row('What people see', removable: true)];
  }

  @override
  Widget build(BuildContext context) {
    final dim = TextStyle(color: context.colors.dim);
    return SubPage(
      top: const PageHead(),
      child: ListenableBuilder(
        listenable: online!,
        builder: (context, _) => FutureBuilder(
          future: online!.waiting(),
          builder: (context, waiting) => ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              const PageTitle('Account'),
              ValueRow('Sign out', under: 'On this phone', forward: true, onTap: () => _leave(online!.signOut)),
              ValueRow(
                'Sign out on all phones',
                under: 'On every phone with this account',
                forward: true,
                onTap: () => _leave(online!.signOutEverywhere),
              ),
              ValueRow(
                'Blocked people',
                value: _blocked == null ? null : '$_blocked',
                forward: _blocked == null,
                onTap: _openBlocked,
              ),
              ValueRow(
                'Delete account',
                under: 'Your profile, plans and followers, for good',
                forward: true,
                onTap: _delete,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
                child: Text('Your workouts stay on this phone, whatever you do here.', style: dim),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                child: Text('To remove them too, uninstall Brawno.', style: dim),
              ),
              if ((waiting.data?.isNotEmpty ?? false) || _chosen(dim).isNotEmpty) ...[
                const SectionTitle('Not sent yet'),
                ..._chosen(dim),
                for (final change in waiting.data ?? const <Outgoing>[]) _change(change, dim),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
