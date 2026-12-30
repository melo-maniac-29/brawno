/// Your own profile, under You: what others see, your plans, and your account.
library;

import 'package:fit_app/coach/coach.dart';
import 'package:fit_app/coach/entries.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/edit_profile_page.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/people_page.dart';
import 'package:fit_app/online/person_page.dart';
import 'package:fit_app/online/published.dart';
import 'package:fit_app/online/sign_in.dart';
import 'package:fit_app/plans/paged_plans.dart';
import 'package:fit_app/plans/plan_row.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/plans/share_page.dart';
import 'package:fit_app/plans/wording.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' show Outgoing;
import 'package:fit_app/team/session.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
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

/// [me] is null when the service could not be asked: [problem] says why.
typedef _Data = ({Me? me, String? problem, List<Outgoing> waiting});

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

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

  @override
  void initState() {
    super.initState();
    online!.addListener(_again);
  }

  @override
  void dispose() {
    online!.removeListener(_again);
    super.dispose();
  }

  Future<_Data> _load() async {
    Me? me;
    String? problem;
    if (online!.signedIn) {
      try {
        me = await online!.ask((api) => api.me());
      } on Problem catch (p) {
        problem = p.sentence;
      }
    }
    return (me: me, problem: problem, waiting: await online!.waiting());
  }

  Future<void> _open(Widget page) async {
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));
    if (mounted) _again();
  }

  Future<void> _publish() async {
    final weeks = await store.weeks();
    final routines = await store.routines();
    if (!mounted) return;
    final chosen = await chooseOption<SharePage>(
      context,
      title: 'Publish',
      about: weeks.isEmpty && routines.isEmpty ? 'Make a plan or a workout first, under Plans.' : null,
      options: [
        for (final w in weeks)
          (SharePage(weekId: w.id), Icons.calendar_view_week_outlined, w.name, daysAWeek(w.days.nonNulls.length)),
        for (final r in routines) (SharePage(routineId: r.id), Icons.fitness_center, r.name, 'One workout'),
      ],
    );
    if (chosen != null && mounted) await _open(chosen);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Loader(
        header: const PageTop(back: true, title: 'Profile'),
        of: _asked,
        load: _load,
        builder: (context, data) => online!.signedIn ? _signedIn(context, data) : _signedOut(context),
      ),
    ),
  );

  Widget _signedOut(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const PageTop(back: true, title: 'Profile'),
      Expanded(
        child: FillScroll(
          end: true,
          children: [
            const Say('Sign in to publish your plans and follow people.'),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
              child: Text(
                'Everything else works without it. $whatIsStored',
                style: TextStyle(color: context.colors.dim),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
              child: MainButton('Sign in', () => ensureSignedIn(context, 'For publishing and following.')),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _signedIn(BuildContext context, _Data data) {
    final (:me, :problem, :waiting) = data;
    final adult = me?.adult ?? online!.adult;
    final dim = TextStyle(color: context.colors.dim);
    Widget row(String label, VoidCallback onTap) => Ruled(
      onTap: onTap,
      child: Row(
        children: [
          Expanded(child: Text(label)),
          const Icon(Icons.chevron_right),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageTop(
          back: true,
          title: 'Profile',
          action: me == null || !adult ? null : SlantButton('Edit', () => _open(EditProfilePage(me.profile))),
        ),
        Expanded(
          child: PagedPlans(
            key: ValueKey(_asked),
            source: adult && me != null ? _plans : const _None(),
            filter: planFilter(),
            heading: 'Your published plans',
            leading: [
              if (problem != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                  child: Text(problem, style: dim),
                ),
              if (!adult)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                  child: Text(
                    'You are under 18, so nobody else sees a profile, and publishing waits until you are 18.',
                    style: dim,
                  ),
                )
              else if (me != null) ...[
                if (me.profile.name.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                    child: Text('Nothing is shown about you yet. Tap Edit to add your name.', style: dim),
                  )
                else ...[
                  ProfileHead(me.profile),
                  ProfileLinks(me.profile.links),
                  const SizedBox(height: 8),
                ],
              ],
              if (adult) ...[row('Publish a plan or workout', _publish), const CoachStart()],
              row('Following', () => _open(const PeoplePage(blocked: false))),
              row('Blocked', () => _open(const PeoplePage(blocked: true))),
              row('Sign out or delete account', () => _open(const AccountPage())),
              if (waiting.isNotEmpty) ...[
                const SectionTitle('Changes on their way'),
                for (final change in waiting) _change(change, dim),
              ],
            ],
            row: (plan) => PlanRow(plan, byline: false),
          ),
        ),
      ],
    );
  }

  Widget _change(Outgoing change, TextStyle dim) => Ruled(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(change.label),
        if (change.failed case final reason?)
          Text(reason, style: TextStyle(color: context.colors.hotText))
        else
          Text('Waiting to be sent. ${online!.whyWaiting(DateTime.now())}', style: dim),
        TextAction('Remove', () => online!.dismiss(change), semanticLabel: 'Remove ${change.label}'),
      ],
    ),
  );
}

class _None implements Plans {
  const _None();

  @override
  Future<PlanResults> find(PlanFilter filter, {String? after, int limit = 20}) async =>
      (plans: <PlanCard>[], next: null);
}

/// Signing out, and deleting the account.
class AccountPage extends StatefulWidget {
  const AccountPage({super.key});

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  var _busy = false;

  Future<List<Outgoing>> _unsent() async => [...(await online!.waiting()).where((c) => c.failed == null)];

  /// That someone can still read, when they can: the end of coaching has not reached the service.
  Future<bool> _leaveUnended(Outgoing end, int others) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const Text('Sign out?'),
          content: Text(
            '${end.label.substring(endLabel.length)} can still see your training, because ending has not been sent. '
            '${online!.whyNotEnded()}'
            '${others > 0 ? '\n\nOther changes that have not been sent are thrown away too.' : ''}',
          ),
          actionsOverflowButtonSpacing: 8,
          actions: [
            TextAction('Sign out anyway', () => Navigator.pop(context, true)),
            const SizedBox(width: 16),
            SlantButton('Stay signed in', () => Navigator.pop(context, false)),
          ],
        ),
      ) ??
      false;

  /// Asks first, when something would be lost.
  Future<void> _leave(Future<void> Function() act, {bool ask = true}) async {
    if (_busy) return;
    _busy = true;
    try {
      var waiting = await _unsent();
      Outgoing? end() => waiting.where((c) => c.label.startsWith(endLabel)).firstOrNull;
      // Deleting the account ends it too. Otherwise the end is tried once more before it is lost.
      if (ask && end() != null) {
        await online!.flush();
        waiting = await _unsent();
      }
      final unsent = waiting.length;
      if (!mounted || !online!.signedIn) return;
      if (ask && end() != null) {
        if (!await _leaveUnended(end()!, unsent - 1) || !mounted) return;
      } else if (ask && unsent > 0) {
        final sure = await confirm(
          context,
          title: 'Sign out?',
          body: unsent == 1
              ? 'One change has not been sent. Signing out throws it away.'
              : '$unsent changes have not been sent. Signing out throws them away.',
          action: 'Sign out',
          cancel: 'Stay signed in',
        );
        if (!sure || !mounted) return;
      }
      final navigator = Navigator.of(context);
      final account = online!.accountId!, messenger = ScaffoldMessenger.of(context);
      if (!await attempt(context, act)) return;
      navigator.pop();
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
          'Your profile, your published plans, whom you follow and whom you block are removed for good. '
          'Plans other people saved stay on their phones. Your training on this phone is not touched.',
      action: 'Delete account',
      cancel: 'Keep my account',
    );
    if (sure && mounted) await _leave(online!.deleteAccount, ask: false);
  }

  @override
  Widget build(BuildContext context) {
    final dim = TextStyle(color: context.colors.dim);
    Widget option(String label, String under, VoidCallback onTap) => Ruled(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label),
          Text(under, style: dim),
        ],
      ),
    );
    return SubPage(
      top: const PageTop(back: true, title: 'Account'),
      child: ListView(
        children: [
          option('Sign out', 'On this phone.', () => _leave(online!.signOut)),
          option(
            'Sign out everywhere',
            'On every phone signed in to this account.',
            () => _leave(online!.signOutEverywhere),
          ),
          option('Delete account', 'Removes your profile and published plans for good.', _delete),
        ],
      ),
    );
  }
}
