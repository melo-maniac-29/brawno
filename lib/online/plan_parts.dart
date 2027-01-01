/// What a published plan's page has beside a shipped one's: who made it, and what can be done.
library;

import 'package:fit_app/online/actions.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/person_page.dart';
import 'package:fit_app/online/platform.dart';
import 'package:fit_app/online/sign_in.dart';
import 'package:fit_app/plans/wording.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:material_ui/material_ui.dart';

bool _mine(Published plan) => plan.author.id == online!.accountId;

/// Share the link; report and block, unless it is your own.
Widget publishedActions(BuildContext context, Published plan) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    PillButton('Share', () => attempt(context, () => shareText(online!.shareLink(plan.id)))),
    if (_mine(plan))
      IconButton(tooltip: 'Take down', icon: const Glyph(Glyphs.bin), onPressed: () => takeDown(context, plan))
    else
      moreButton(
        context,
        plan: true,
        reportId: plan.id,
        reportName: plan.title,
        accountId: plan.author.id,
        person: plan.author.name,
        onBlocked: () => Navigator.of(context).popUntil((route) => route.isFirst),
      ),
  ],
);

/// Takes your plan out of the lists for everyone. True when done or waiting to be sent.
Future<bool> takeDown(BuildContext context, Published plan) async {
  final navigator = Navigator.of(context);
  final sure = await confirm(
    context,
    title: 'Take down ${plan.title}?',
    body: 'Nobody can find or open it any more. Phones that saved it keep their copy.',
    action: 'Take down',
    cancel: 'Leave it up',
  );
  if (!sure || !context.mounted) return false;
  final sent = await send(
    context,
    'Take down ${plan.title}',
    'DELETE',
    '/v1/plans/${plan.id}',
    done: 'Taken down.',
    account: plan.author.id,
  );
  if (sent) navigator.pop();
  return sent;
}

/// Who made it, right under the title, opening their page.
Widget publishedBy(BuildContext context, Published plan) {
  final handle = plan.author.handle;
  return TextAction(
    'By ${plan.author.name}',
    handle == null || _mine(plan)
        ? null
        : () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => PersonPage(handle))),
  );
}

/// How many train with it, where it stands, and whether to be counted.
class PublishedAbout extends StatefulWidget {
  const PublishedAbout(this.plan, {super.key});
  final Published plan;

  @override
  State<PublishedAbout> createState() => _PublishedAboutState();
}

class _PublishedAboutState extends State<PublishedAbout> {
  var _counted = false;
  var _busy = false;

  Published get _plan => widget.plan;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    final account = online!.accountId;
    if (account == null) return;
    final counted = await store.counted(account: account, planId: _plan.id);
    if (mounted && account == online!.accountId) setState(() => _counted = counted);
  }

  Future<void> _count(bool wanted) async {
    if (_busy) return;
    _busy = true;
    try {
      if (!await ensureSignedIn(context, 'Sign in to be counted.') || !mounted) return;
      if (_mine(_plan)) return;
      final account = online!.accountId!;
      await store.setCounted(account: account, planId: _plan.id, counted: wanted);
      if (!mounted) return;
      final path = '/v1/plans/${_plan.id}/use';
      final sent = await send(
        context,
        '${wanted ? 'Count me on' : 'Stop counting me on'} ${_plan.title}',
        'POST',
        path,
        body: {'consent': wanted},
        account: account,
      );
      // A session that ended on the way keeps the change for signing in again: the switch says what
      // will be sent.
      final kept = !sent && (await store.outbox(account: account)).any((c) => c.failed == null && c.path == path);
      if (!sent && !kept) await store.setCounted(account: account, planId: _plan.id, counted: !wanted);
      if (kept && mounted) setState(() => _counted = wanted);
      await _read();
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final status = switch (_plan.status) {
      PlanStatus.listed => null,
      PlanStatus.waiting => 'Waiting for review. It opens by its link but is not in the lists yet.',
      PlanStatus.hidden => 'Hidden after reports, until a person has looked.',
      PlanStatus.rejected => 'Not accepted. Change it and publish it again.',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_plan.uses > 0) Text(trainWithIt(_plan.uses), style: TextStyle(color: c.dim)),
              if (status != null) Text(status),
            ],
          ),
        ),
        if (!_mine(_plan))
          SwitchRow(
            'Count me as training with it',
            under: 'Only the number of people is shown.',
            value: _counted,
            onChanged: _count,
          ),
        const SizedBox(height: 8),
      ],
    );
  }
}
