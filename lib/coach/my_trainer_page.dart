/// "My trainer" under You: who, what is shared, what they changed, and the way to end it.
library;

import 'package:fit_app/coach/accept_page.dart';
import 'package:fit_app/coach/changes.dart';
import 'package:fit_app/coach/coach.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

class MyTrainerPage extends StatefulWidget {
  const MyTrainerPage({super.key});

  @override
  State<MyTrainerPage> createState() => _MyTrainerPageState();
}

class _MyTrainerPageState extends State<MyTrainerPage> {
  String? _offline;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      await coaching!.refresh();
    } on Problem catch (p) {
      if (mounted) setState(() => _offline = p.sentence);
    }
  }

  Future<void> _share(List<bool> shared) => attempt(context, () async {
    final messenger = ScaffoldMessenger.of(context);
    final sent = await coaching!.share(history: shared[0], weight: shared[1], notes: shared[2]);
    if (sent == Sent.later) showNote(messenger, 'This reaches the service when you are connected.');
  });

  Future<void> _end(String name) async {
    final keep = await chooseOption<bool>(
      context,
      title: 'End coaching with $name?',
      about: 'Either way the service deletes its copy of your training.',
      options: [
        (
          false,
          Icons.delete_outline,
          'End, and erase their copy',
          'Their app erases what it has. We cannot undo screenshots or notes they made.',
        ),
        (true, Icons.folder_outlined, 'End, and let them keep it', 'What they have stays with them. Nothing new does.'),
      ],
    );
    if (keep == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    await attempt(context, () async {
      final sent = await coaching!.end(keep: keep);
      showNote(
        messenger,
        sent == Sent.now ? 'Coaching has ended.' : 'Coaching ends when you are connected. Nothing more is sent.',
      );
    });
  }

  @override
  Widget build(BuildContext context) => SubPage(
    top: const PageTop(back: true, title: 'My trainer'),
    child: ListenableBuilder(listenable: coaching!, builder: (context, _) => _body(context)),
  );

  Widget _body(BuildContext context) {
    final part = coaching!;
    final mine = part.mine;
    final c = context.colors;
    final dim = TextStyle(color: c.dim);
    Widget words(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
      child: Text(text, style: dim),
    );
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        if (mine != null) ...[
          Say(mine.name),
          words('Your trainer since ${fullDay(DateTime.fromMillisecondsSinceEpoch(mine.fromMs), DateTime.now())}.'),
          const SectionTitle('What they see'),
          words(alwaysShared.replaceFirst('from today', 'since that day')),
          for (final (i, (choice, on)) in [
            (choices[0], mine.history),
            (choices[1], mine.weight),
            (choices[2], mine.notes),
          ].indexed)
            SwitchRow(
              choice,
              value: on,
              onChanged: (value) => _share([mine.history, mine.weight, mine.notes]..[i] = value),
            ),
          if (part.changes.isNotEmpty) ...[
            const SectionTitle('What they changed'),
            for (final change in part.changes)
              Ruled(
                line: false,
                onTap: () => openChange(context, change),
                child: Row(
                  spacing: 16,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(changeTitle(change, mine.name)),
                          if (change.asked) Text('You asked for the old one back', style: dim),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right, color: c.dim),
                  ],
                ),
              ),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 32, 24, 0),
            child: SlantButton('End coaching', () => _end(mine.name), wide: true),
          ),
        ] else ...[
          if (part.ending) words('Coaching ends when you are connected. Nothing more is sent.'),
          for (final invitation in part.invitations) ...[
            Say('${invitation.name} wants to be your trainer.'),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: MainButton('See what that means', () => openAccept(context, code: invitation.code)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
              child: SlantButton('Say no', () => attempt(context, () => part.decline(invitation.code))),
            ),
          ],
          if (part.invitations.isEmpty && !part.ending) const Say('You have no trainer.'),
        ],
        if (_offline != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
            child: Text(_offline!, style: dim),
          ),
      ],
    );
  }
}
