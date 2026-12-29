/// Getting others in: a code to read out, a link to send, and friends to ask.
library;

import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/platform.dart';
import 'package:fit_app/team/session.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

class InvitePage extends StatefulWidget {
  const InvitePage({super.key});

  @override
  State<InvitePage> createState() => _InvitePageState();
}

class _InvitePageState extends State<InvitePage> {
  final _invited = <String>{};

  Future<List<Person>> _load() async {
    await team!.refresh();
    return team!.hosting ? team!.friends() : const [];
  }

  Future<void> _invite(Person person) async {
    if (await attempt(context, () => team!.invite(person.id)) && mounted) setState(() => _invited.add(person.id));
  }

  @override
  Widget build(BuildContext context) => SubPage(
    top: const PageTop(back: true, title: 'Invite'),
    child: ListenableBuilder(
      listenable: team!,
      builder: (context, _) {
        final c = context.colors;
        final code = team!.info?.code;
        final link = team!.info?.link;
        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            if (!team!.attached)
              const Say('The team workout is over.')
            else if (!team!.hosting)
              const Say('Only the one who started it can invite.')
            else ...[
              if (code != null) ...[
                const Say('They type this code under Train together.'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '${code.substring(0, code.length ~/ 2)} ${code.substring(code.length ~/ 2)}',
                      semanticsLabel: 'Code: ${code.split('').join(' ')}',
                      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
                      style: Theme.of(context).textTheme.displaySmall!.copyWith(fontSize: 56, letterSpacing: 2),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
                  child: MainButton(
                    'Share link',
                    link == null ? null : () => attempt(context, () => shareText('Train with me on Brawno: $link')),
                    icon: Icons.ios_share,
                  ),
                ),
              ],
              const SectionTitle('Ask someone you follow'),
              Loader(
                load: _load,
                builder: (context, friends) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (friends.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Text(
                          'People you follow who follow you back show up here.',
                          style: TextStyle(color: c.dim),
                        ),
                      ),
                    for (final person in friends)
                      Ruled(
                        child: Row(
                          spacing: 16,
                          children: [
                            Expanded(child: Text(person.name)),
                            SlantButton(
                              _invited.contains(person.id) ? 'Asked' : 'Invite',
                              _invited.contains(person.id) ? null : () => _invite(person),
                              semanticLabel: '${_invited.contains(person.id) ? 'Asked' : 'Invite'} ${person.name}',
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        );
      },
    ),
  );
}
