/// Publishing a week or a workout: what others will see, then sending it, changing it or taking it down.
library;

import 'package:fit_app/library/wording.dart';
import 'package:fit_app/online/actions.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/edit_profile_page.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/rules.dart';
import 'package:fit_app/online/plan_parts.dart';
import 'package:fit_app/online/sign_in.dart';
import 'package:fit_app/plans/wording.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/workout/routine_draft.dart';
import 'package:fit_app/workout/sections.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/rows.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// [plan] as it may leave the phone: without the notes the person wrote for themselves.
Plan publishable(Plan plan) => Plan(
  title: plan.title,
  about: plan.about,
  author: '',
  place: plan.place,
  days: plan.days,
  week: plan.week,
  routines: [
    for (final r in plan.routines)
      Routine(
        id: r.id,
        name: r.name,
        exercises: [
          for (final e in r.exercises)
            RoutineExercise(
              exerciseId: e.exerciseId,
              section: e.section,
              notes: '',
              sets: e.sets,
              alternatives: e.alternatives,
            ),
        ],
      ),
  ],
);

typedef _Data = ({Map<String, Exercise> exercises, String? id, Published? there, bool waiting});

class PublishPage extends StatefulWidget {
  /// [localId] is the week's or the routine's on this phone.
  const PublishPage(this.plan, {super.key, required this.week, required this.localId});
  final Plan plan;
  final bool week;
  final int localId;

  @override
  State<PublishPage> createState() => _PublishPageState();
}

class _PublishPageState extends State<PublishPage> {
  var _busy = false;
  var _asked = 0;

  Plan get _plan => widget.plan;

  Future<_Data> _load() async {
    final account = online!.accountId;
    final id = account == null
        ? null
        : await online!.publishedAs(account: account, week: widget.week, localId: widget.localId);
    Published? there;
    if (id != null) {
      try {
        there = (await online!.ask((api) => api.plan(id))).summary;
      } on Problem {
        // Not sent yet, or no internet: the page says what is waiting.
      }
    }
    final waiting = (await online!.waiting()).any((c) => c.failed == null && c.path == '/v1/plans/$id');
    return (
      exercises: await exercisesById([
        for (final r in _plan.routines)
          for (final e in r.exercises) ...[e.exerciseId, ...e.alternatives],
      ]),
      id: id,
      there: there,
      waiting: waiting,
    );
  }

  /// Others open the author from the plan, which takes a name and a handle.
  Future<bool> _named() async {
    final Me me;
    try {
      me = await online!.ask((api) => api.me());
    } on Problem catch (p) {
      // Offline the service checks it when the plan arrives.
      if (p.waits) return true;
      rethrow;
    }
    if (!me.adult) throw Problem('adults_only');
    if (me.profile.name.isNotEmpty && me.profile.handle != null) return true;
    if (!mounted) return false;
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute<bool>(
        builder: (_) => EditProfilePage(me.profile, why: 'Others see your name and username with your plan.'),
      ),
    );
    return saved ?? false;
  }

  Future<void> _publish() async {
    if (_busy) return;
    _busy = true;
    try {
      final before = online!.accountId;
      if (!await ensureSignedIn(context, 'Sign in to publish a plan.') || !mounted) return;
      // Everything from here on is for this account.
      final account = online!.accountId;
      if (before == null && account != null) {
        final earlier = await online!.publishedAs(account: account, week: widget.week, localId: widget.localId);
        if (!mounted) return;
        if (earlier != null) {
          showNote(ScaffoldMessenger.of(context), 'You published this before. Check what it says now.');
          Navigator.pop(context);
          return;
        }
      }
      var named = false;
      if (!await attempt(context, () async => named = await _named()) || !named || !mounted || account == null) return;
      final messenger = ScaffoldMessenger.of(context);
      await attempt(context, () async {
        final json = await store.writePlan(plan: publishable(_plan));
        final sent = await online!.publish(
          'Publish ${_plan.title}',
          json,
          account: account,
          week: widget.week,
          localId: widget.localId,
        );
        if (sent == Sent.later) return showNote(messenger, sentLater());
        showNote(messenger, 'Sent.');
      });
      if (mounted) setState(() => _asked++);
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    const back = PageTop(back: true);
    return Scaffold(
      body: SafeArea(
        child: Loader(
          header: back,
          of: _asked,
          load: _load,
          builder: (context, data) => Column(
            children: [
              back,
              Expanded(child: _preview(context, data)),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                child: Column(
                  children: [
                    BigButton(data.id == null ? 'Publish' : 'Update what others see', _publish),
                    const RulesLine('Publishing'),
                    if (data.there case final there?)
                      TextAction('Take down', () async {
                        if (await takeDown(context, there) && mounted) setState(() => _asked++);
                      }, center: true),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _preview(BuildContext context, _Data data) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final dim = TextStyle(color: c.dim);
    final standing = data.waiting
        ? 'Waiting to be sent.'
        : switch (data.there?.status) {
            null => null,
            PlanStatus.listed => 'Published. It is in the lists.',
            PlanStatus.waiting => 'Waiting for review. It opens by its link but is not in the lists yet.',
            final status => '${statusName(status)}.',
          };
    return ListView(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              if (standing != null) Semantics(liveRegion: true, child: Text(standing, style: text.titleSmall)),
              Text('Others will see', style: dim),
              Semantics(header: true, child: Text(_plan.title, style: text.headlineLarge)),
              if (_plan.about.isNotEmpty) Text(_plan.about),
              Text(
                '${placeName(_plan.place)}, ${_plan.week.isEmpty ? 'one workout' : daysAWeek(_plan.days.toInt())}',
                style: dim,
              ),
              Text(
                'Your name and profile are shown with it. Your notes, weights and history are left out. '
                'A person looks at your first plan before it is listed.',
                style: dim,
              ),
            ],
          ),
        ),
        for (final routine in _plan.routines) ...[
          SectionTitle(routine.name),
          ...inSections(routine.exercises, (e) => e.section, (entry) {
            final e = data.exercises[entry.exerciseId];
            if (e == null) return null;
            final swaps = [for (final id in entry.alternatives) ?data.exercises[id]?.name];
            return NameRow(
              line: false,
              name: e.name,
              under: [workSummary(e, entry), if (swaps.isNotEmpty) 'Or ${swaps.join(', ')}'].join('\n'),
            );
          }),
        ],
        const SizedBox(height: 24),
      ],
    );
  }
}
