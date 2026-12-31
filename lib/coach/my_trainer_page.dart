/// "My trainer" under You: who, what they changed, what they see, and the way to end it.
library;

import 'package:fit_app/coach/accept_page.dart';
import 'package:fit_app/coach/changes.dart';
import 'package:fit_app/coach/coach.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:material_ui/material_ui.dart';

/// How many changes are listed before "All changes".
const _listed = 5;

class MyTrainerPage extends StatefulWidget {
  const MyTrainerPage({super.key});

  @override
  State<MyTrainerPage> createState() => _MyTrainerPageState();
}

class _MyTrainerPageState extends State<MyTrainerPage> {
  String? _offline;
  var _all = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      await coaching!.refresh();
    } on Problem catch (p) {
      if (mounted) setState(() => _offline = p.code == 'not_found' ? noCoaching : p.sentence);
    }
  }

  Future<void> _share(List<bool> shared) => attempt(context, () async {
    final messenger = ScaffoldMessenger.of(context);
    final sent = await coaching!.share(history: shared[0], weight: shared[1], notes: shared[2]);
    if (sent == Sent.later) showNote(messenger, 'It is sent when you are online.');
  });

  Future<void> _end(String name) async {
    final yes = await confirm(
      context,
      title: 'End coaching with $name?',
      body: endWords(name),
      action: 'End coaching',
      cancel: 'Go on with $name',
    );
    if (!yes || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    await attempt(context, () async {
      final sent = await coaching!.end();
      showNote(
        messenger,
        sent == Sent.now ? 'Coaching has ended.' : 'Coaching ends when you are connected. Nothing more is sent.',
      );
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PageHead(),
          Expanded(
            child: ListenableBuilder(listenable: coaching!, builder: (context, _) => _body(context)),
          ),
        ],
      ),
    ),
  );

  Widget _body(BuildContext context) {
    final part = coaching!;
    final mine = part.mine;
    final dim = AppType.text.copyWith(color: context.colors.dim);
    Widget words(String text, {TextStyle? style, double below = 8}) => Padding(
      padding: EdgeInsets.fromLTRB(24, 0, 24, below),
      child: Text(text, style: style ?? dim),
    );
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        if (mine != null) ...[
          words('Your trainer', below: 0),
          PageTitle(mine.name),
          words('Since ${_since(mine.fromMs)}'),
          if (mine.update) words('Update Brawno to see this change.'),
          if (part.changes.isNotEmpty) ...[
            const SectionTitle('What changed'),
            for (final change in _all ? part.changes : part.changes.take(_listed))
              ValueRow(
                change.days.length == 1 ? weekdayNames[change.days.single.day] : 'Your plan',
                under: _under(change),
                forward: true,
                onTap: () => openChange(context, change),
              ),
            if (!_all && part.changes.length > _listed)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: QuietAction('All changes', () => setState(() => _all = true)),
                ),
              ),
          ],
          SectionTitle('${mine.name} sees'),
          words(alwaysShared.replaceFirst(' from today', ''), style: AppType.text),
          for (final (i, (choice, on)) in [
            (choices[0], mine.history),
            (choices[1], mine.weight),
            (choices[2], mine.notes),
          ].indexed)
            SwitchRow(
              choice,
              says: choiceSays(i, mine.name),
              value: on,
              onChanged: (value) => _share([mine.history, mine.weight, mine.notes]..[i] = value),
            ),
          words(
            'Lines that repeat yours are removed. Your trainer’s own words about your notes stay until coaching ends.',
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
            child: Align(alignment: Alignment.centerLeft, child: QuietAction('End coaching', () => _end(mine.name))),
          ),
        ] else ...[
          if (part.ending) words('Coaching ends when you are connected. Nothing more is sent.'),
          for (final invitation in part.invitations) ...[
            PageTitle('${invitation.name} wants to be your trainer'),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: BigButton('See what that means', () => openAccept(context, code: invitation.code)),
            ),
            Center(
              child: QuietAction('Say no', () => attempt(context, () => part.decline(invitation.code)), centred: true),
            ),
          ],
          if (part.invitations.isEmpty && !part.ending) ...[
            const PageTitle('You have no trainer'),
            words(
              'A trainer sees your workouts and can change your plan. Ask yours for a code. Trainers are for 18 '
              'and over.',
              style: AppType.say,
              below: 20,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: BigButton('I have a code', () => openAccept(context)),
            ),
          ],
        ],
        if (_offline != null) words(_offline!),
      ],
    );
  }

  String _since(int ms) {
    final day = dayOf(ms);
    return '${day.day} ${monthName(day, DateTime.now())}';
  }

  String _under(CoachChange change) {
    final asked = change.asked ? 'You asked for the old one back' : null;
    if (change.days.length == 1) return [changeWords(change.days.single), ?asked].join('. ');
    return ['On ${_since(change.atMs)}', ?asked].join('. ');
  }
}
