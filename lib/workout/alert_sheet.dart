/// Asked once, before Android is: may the phone say when a rest is over? The first of the three
/// questions in `questions.dart`.
library;

import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/sheet.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:material_ui/material_ui.dart';

Future<void> askAboutAlerts(BuildContext context) async {
  final yes = await openSheet<bool>(
    context,
    (context) => SheetPage(
      'Tell you when rest is over?',
      [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: Text('Also when the phone is locked or in your pocket.', style: AppType.text),
        ),
      ],
      foot: sheetFoot(BigButton('Yes, tell me', () => Navigator.pop(context, true)), [
        QuietAction('No, thanks', () => Navigator.pop(context, false), centred: true),
      ]),
    ),
  );
  // A sheet swiped away is a no. Settings turns it on.
  await live.setAlerts(yes ?? false);
}
