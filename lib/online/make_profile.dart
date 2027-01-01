/// A first profile, made from Friends: a name, a drawn face, and who may see one's training.
library;

import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/edit_profile_page.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/profile_page.dart' show keptProfile, refreshAccount;
import 'package:fit_app/online/see_page.dart';
import 'package:fit_app/online/shown.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/face.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/you/avatar_page.dart';
import 'package:material_ui/material_ui.dart';

/// The three steps. Left at any of them, what was saved stays.
Future<void> makeProfile(BuildContext context, Profile me, DateTime Function() now) async {
  final navigator = Navigator.of(context), messenger = ScaffoldMessenger.of(context);
  final named = await navigator.push(MaterialPageRoute<bool>(builder: (_) => EditProfilePage(me)));
  if (named != true) return;
  await refreshAccount(online!, now());
  final saved = keptProfile(online!) ?? me;
  // Opened on the ready face, so that nobody starts from nothing. The way back is "Later".
  final face = await navigator.push(MaterialPageRoute<String>(builder: (_) => AvatarPage(readyFace(saved.id))));
  if (face != null) {
    try {
      await online!.change(
        'Change your profile',
        'PUT',
        '/v1/me/profile',
        account: saved.id,
        body: {
          'avatar': face,
          'name': saved.name,
          'handle': saved.handle,
          'line': saved.line,
          'town': saved.town,
          'links': [
            for (final url in saved.links) {'url': url},
          ],
        },
      );
    } on Object catch (e) {
      showNote(messenger, errorText(e));
    }
  }
  await navigator.push(MaterialPageRoute<void>(builder: (_) => WhoMaySeePage(now: now)));
}

/// "Who may see your training?": three rows, each "Nobody" until chosen.
class WhoMaySeePage extends StatefulWidget {
  const WhoMaySeePage({super.key, this.now = DateTime.now});
  final DateTime Function() now;

  @override
  State<WhoMaySeePage> createState() => _WhoMaySeePageState();
}

class _WhoMaySeePageState extends State<WhoMaySeePage> {
  var _asked = 0;

  Future<void> _ask(Graph g, Shown shown) => askWhoSees(context, widget.now, g, shown, (change) async {
    await changeShown(context, widget.now, change);
    if (mounted) setState(() => _asked++);
  });

  @override
  Widget build(BuildContext context) => SubPage(
    top: const PageHead(),
    foot: BigButton('Done', () => Navigator.pop(context)),
    child: Loader(
      part: true,
      of: _asked,
      load: () => loadShown(online!),
      builder: (context, shown) => ListView(
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          const PageTitle('Who may see your training?'),
          // Null where the service does not know this yet: there is nothing to choose.
          if (shown != null)
            for (final (g, name) in const [
              (Graph.week, 'My week'),
              (Graph.year, 'My year'),
              (Graph.lift, 'One exercise'),
            ])
              ValueRow(name, value: whoSees(shown.of(g)), onTap: () => _ask(g, shown)),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
            child: Text(
              'Your name, username and face can be seen by anyone. You can change all of this later.',
              style: AppType.small.copyWith(color: context.colors.dim),
            ),
          ),
        ],
      ),
    ),
  );
}
