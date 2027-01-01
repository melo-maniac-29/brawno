import 'package:fit_app/first/setup_page.dart';
import 'package:fit_app/progress/backup_page.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// The first thing a new person sees.
class WelcomePage extends StatefulWidget {
  const WelcomePage({super.key});

  @override
  State<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends State<WelcomePage> {
  final _choices = SetupChoices();

  void _open(Widget page, {String? name}) {
    // A second tap, before the next page has covered this one.
    if (!ModalRoute.of(context)!.isCurrent) return;
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        settings: RouteSettings(name: name),
        builder: (_) => page,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The name is a sign, not something to read: it grows less.
            MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3, child: const Brand()),
            Expanded(
              child: LayoutBuilder(
                builder: (context, size) => SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: size.maxHeight - 12),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 12,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 16),
                          child: Headline(
                            'Three questions, then you know what to do.',
                            footScrolls(context) ? AppType.question : AppType.welcome,
                            header: true,
                          ),
                        ),
                        Text(
                          'Where you train, how many days, and whether you have lifted before. '
                          'Your week is ready in a minute.',
                          style: AppType.text.copyWith(color: context.colors.dim),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            pageFoot(
              Column(
                children: [
                  BigButton('Find my plan', () => _open(WherePage(_choices), name: wherePageName)),
                  QuietAction('I used Brawno before', () => _open(const BackupPage(welcome: true)), centred: true),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
