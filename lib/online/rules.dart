/// The rules, said where something becomes public.
library;

import 'package:fit_app/online/platform.dart';
import 'package:fit_app/online/site.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:material_ui/material_ui.dart';

Future<void> openRules(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await openLink(rulesLink);
  } on Object {
    showNote(messenger, 'The rules could not be opened. They are at ${rulesLink.replaceFirst('https://', '')}.');
  }
}

/// "Saving means you accept the rules.", or publishing. The whole line opens them.
class RulesLine extends StatelessWidget {
  const RulesLine(this.doing, {super.key});

  /// What accepts them: "Saving" or "Publishing".
  final String doing;

  @override
  Widget build(BuildContext context) => Semantics(
    link: true,
    child: InkWell(
      onTap: () => openRules(context),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Center(
          heightFactor: 1,
          child: Text.rich(
            TextSpan(
              text: '$doing means you accept ',
              children: const [
                TextSpan(
                  text: 'the rules',
                  style: TextStyle(decoration: TextDecoration.underline),
                ),
                TextSpan(text: '.'),
              ],
            ),
            textAlign: TextAlign.center,
            style: AppType.small.copyWith(color: context.colors.dim),
          ),
        ),
      ),
    ),
  );
}
