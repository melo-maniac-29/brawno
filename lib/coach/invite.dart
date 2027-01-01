/// A trainer's invitation: a code to read out, or to send with a link.
library;

import 'package:fit_app/online/site.dart';
import 'package:fit_app/coach/coach.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/platform.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:material_ui/material_ui.dart';

/// The link that opens the accept page with [code].
String inviteLink(String code) => 'brawno://coach/$code';

/// False where the service has nothing of coaching, which is left to the page to say.
Future<bool> openInvite(BuildContext context) async {
  Invited? made;
  var none = false;
  final asked = await attempt(context, () async {
    try {
      made = await coaching!.invite();
    } on Problem catch (p) {
      if (p.code != 'not_found') rethrow;
      none = true;
    }
  });
  if (none) return false;
  if (!asked || !context.mounted) return true;
  final (:code, :expires) = made!;
  await openSheet<void>(
    context,
    (context) => SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetTitle(
            'Invite one person',
            about: 'Read out this code, or send it. It works once, until ${codeDay(expires)}.',
          ),
          BigCode(code),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
            child: BigButton(
              'Send it',
              () => attempt(
                context,
                () => shareText(
                  'Train with me in Brawno. Open ${inviteLink(code)} or sign in and type the code $code under '
                  '$whereCodesGo.',
                ),
              ),
            ),
          ),
          Center(child: QuietAction('Close', () => Navigator.pop(context), centred: true)),
        ],
      ),
    ),
  );
  return true;
}

/// "6 January": a code lives a week, so neither the weekday nor the year says more.
String codeDay(DateTime day) => '${day.day} ${monthName(day, day)}';
