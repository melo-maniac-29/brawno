/// A trainer's invitation: a code to read out, or to send with a link.
library;

import 'package:fit_app/coach/coach.dart';
import 'package:fit_app/online/platform.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// The link that opens the accept page with [code].
String inviteLink(String code) => 'brawno://coach/$code';

Future<void> openInvite(BuildContext context) async {
  Invited? made;
  if (!await attempt(context, () async => made = await coaching!.invite()) || !context.mounted) return;
  final (:code, :expires) = made!;
  await openSheet<void>(
    context,
    (context) => SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetTitle(
            'Invite one person',
            about:
                'Read them this code, or send it. It works once, until ${fullDay(expires, DateTime.now())}. '
                'They see what you will see before they accept.',
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: SelectableText(
                code,
                semanticsLabel: 'Code ${code.split('').join(' ')}',
                style: Theme.of(context).textTheme.headlineMedium!.copyWith(fontSize: 36, color: context.colors.ink),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                MainButton(
                  'Send it',
                  () => attempt(
                    context,
                    () => shareText(
                      'Train with me in Brawno. Open ${inviteLink(code)} or type the code $code under You, '
                      'Profile and publishing.',
                    ),
                  ),
                ),
                SlantButton('Done', () => Navigator.pop(context)),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
