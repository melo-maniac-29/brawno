import 'package:fit_app/first/setup_page.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/progress/backup_page.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/scene.dart';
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
  Widget build(BuildContext context) => Night(child: Builder(builder: _build));

  Widget _build(BuildContext context) {
    final c = context.colors;
    // The sunrise gives way first where there is little room.
    final screen = MediaQuery.sizeOf(context);
    final sunrise = !isBigText(context) && screen.height >= 700;
    return Scaffold(
      body: Stack(
        children: [
          if (sunrise) FirstSky(height: screen.height * 0.7, x: 0.72, y: 0.765, radius: 0.19),
          SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // The name is a sign, not something to read: it grows less.
                MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3, child: const Brand()),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, size) => SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: size.maxHeight - 4),
                        child: Column(
                          mainAxisAlignment: sunrise ? MainAxisAlignment.spaceBetween : MainAxisAlignment.end,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(padding: const EdgeInsets.only(top: 16), child: _Words(size.maxWidth - 48)),
                            Padding(
                              padding: const EdgeInsets.only(top: 20),
                              child: Text(
                                'A plan that fits you, every exercise shown, your weights remembered.',
                                style: AppType.text.copyWith(fontSize: 18),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Column(
                    children: [
                      BigButton('Find my plan', () => _open(WherePage(_choices), name: wherePageName)),
                      // With the online part one signs in before the first use.
                      if (online == null)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Text('Free. No account.', style: AppType.small.copyWith(color: c.dim)),
                        ),
                      QuietAction('I used Brawno before', () => _open(const BackupPage(welcome: true)), centred: true),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The three lines. No word may stand alone anywhere else, so the breaks are written and the size
/// follows the longest line. It is as large as the page allows, so the phone's text size does not
/// make it larger.
class _Words extends StatelessWidget {
  const _Words(this.room);
  final double room;

  @override
  Widget build(BuildContext context) {
    var size = 48.0;
    if (MediaQuery.sizeOf(context).height >= 600) {
      final style = DefaultTextStyle.of(context).style.merge(AppType.welcome);
      final painter = TextPainter(
        text: TextSpan(
          text: 'Know what',
          style: style.copyWith(fontSize: 100, letterSpacing: 100 * AppType.welcome.letterSpacing! / 48),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      // The last dot's own space after it may stand past the margin.
      size = (50 * (room + 1) / painter.width).floorToDouble() * 2;
      size = size.clamp(48, 84);
      painter.dispose();
    }
    return Headline(
      'Walk in.\nKnow what\nto do.',
      AppType.welcome.copyWith(fontSize: size, letterSpacing: size * AppType.welcome.letterSpacing! / 48),
      header: true,
      fixed: true,
      semanticsLabel: 'Walk in. Know what to do.',
    );
  }
}
