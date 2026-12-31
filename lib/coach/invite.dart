/// A trainer's invitation: a code to read out, or to send with a link.
library;

import 'package:fit_app/coach/coach.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/platform.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:material_ui/material_ui.dart';

/// The link that opens the accept page with [code].
String inviteLink(String code) => 'brawno://coach/$code';

/// The code in groups of four, easier to read out. The field that takes it drops the spaces.
String codeGroups(String code) =>
    [for (var i = 0; i < code.length; i += 4) code.substring(i, i + 4 > code.length ? code.length : i + 4)].join(' ');

/// A code as the screen reader says it, letter by letter.
String codeSays(String code) => 'Code ${code.split('').join(' ')}';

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
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: Lean(
              codeGroups(code),
              AppType.sheet.copyWith(fontSize: 40, letterSpacing: 0, color: context.colors.ink),
              semanticsLabel: codeSays(code),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: BigButton(
              'Send it',
              () => attempt(
                context,
                () => shareText(
                  'Train with me in Brawno. Open ${inviteLink(code)} or sign in and type the code $code under '
                  'You, People, Add.',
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
