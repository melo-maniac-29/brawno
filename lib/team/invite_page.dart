/// Getting others in, on a sheet: a code to read out, a link to send, and friends to ask.
library;

import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/platform.dart';
import 'package:fit_app/team/session.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

Future<void> openInvite(BuildContext context) => openSheet<void>(context, (_) => const InviteSheet());

class InviteSheet extends StatefulWidget {
  const InviteSheet({super.key});

  @override
  State<InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends State<InviteSheet> {
  final _invited = <String>{};

  Future<List<Person>> _load() async {
    await team!.refresh();
    return team!.hosting ? team!.friends() : const [];
  }

  Future<void> _invite(Person person) async {
    if (await attempt(context, () => team!.invite(person.id)) && mounted) setState(() => _invited.add(person.id));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: team!,
    builder: (context, _) {
      final c = context.colors;
      final code = team!.info?.code;
      final link = team!.info?.link;
      final ours = team!.attached && team!.hosting;
      return SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetTitle(
              'Invite someone',
              about: !team!.attached
                  ? 'The team workout is over.'
                  : !team!.hosting
                  ? 'Only the person who started it can invite.'
                  : 'They type this code under Train together.',
            ),
            if (ours && code != null) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Lean(
                    '${code.substring(0, code.length ~/ 2)} ${code.substring(code.length ~/ 2)}',
                    AppType.day,
                    semanticsLabel: 'Code: ${code.split('').join(' ')}',
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: BigButton(
                  'Send the link',
                  link == null ? null : () => attempt(context, () => shareText('Train with me on Brawno: $link')),
                ),
              ),
            ],
            Center(child: QuietAction('Close', () => Navigator.pop(context), centred: true)),
            // Under what nearly everyone came for.
            if (ours)
              Loader(
                part: true,
                load: _load,
                builder: (context, friends) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (friends.isNotEmpty) const SectionTitle('Or invite someone you follow'),
                    if (friends.isEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                        child: Text('People appear here when you follow each other.', style: TextStyle(color: c.dim)),
                      ),
                    for (final person in friends)
                      Ruled(
                        child: Row(
                          spacing: 16,
                          children: [
                            Expanded(child: Text(person.name)),
                            SlantButton(
                              _invited.contains(person.id) ? 'Invited' : 'Invite',
                              _invited.contains(person.id) ? null : () => _invite(person),
                              semanticLabel: '${_invited.contains(person.id) ? 'Invited' : 'Invite'} ${person.name}',
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      );
    },
  );
}
