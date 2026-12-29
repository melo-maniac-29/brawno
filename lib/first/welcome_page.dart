import 'package:fit_app/first/ready_plans.dart';
import 'package:fit_app/first/setup_page.dart';
import 'package:fit_app/progress/backup_page.dart';
import 'package:fit_app/ui/shapes.dart';
import 'package:fit_app/ui/theme.dart';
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

  void _start() {
    // A second tap, before the next step has covered this one.
    if (!ModalRoute.of(context)!.isCurrent) return;
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => SetupPage(_choices, first: true)));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, size) => SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: size.maxHeight),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Brand(),
                            // Leaves room for the words, more of it when they are large.
                            _Hero((size.maxHeight - MediaQuery.textScalerOf(context).scale(232)).clamp(200, 440)),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Semantics(
                                header: true,
                                child: Text(
                                  'Know what to lift next, and how',
                                  style: text.headlineLarge!.copyWith(fontSize: 40, height: 1),
                                ),
                              ),
                              const SizedBox(height: 16),
                              Text('Free. No account. Works without internet.', style: TextStyle(color: c.dim)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Padding(padding: const EdgeInsets.fromLTRB(24, 8, 24, 8), child: MainButton('Start training', _start)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: TextAction(
                'Restore from a backup',
                () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const BackupPage(welcome: true))),
                center: true,
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

/// A lat pulldown from behind, in front of the curves of the logo.
class _Hero extends StatelessWidget {
  const _Hero(this.height);
  final double height;

  /// The picture's side when there is the full height for it.
  static const _size = 590.0;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SizedBox(
      height: height,
      child: ClipRect(
        child: Stack(
          children: [
            const Positioned(right: -150, top: 36, height: 383, child: Bowls(0)),
            // To the right of the middle, so the figure stands before the curves.
            Positioned(
              right: -208 * height / 440,
              top: -20,
              width: height * _size / 440,
              height: height * _size / 440,
              // Without tickers only the first picture of the movement shows.
              child: TickerMode(
                enabled: !MediaQuery.disableAnimationsOf(context) && (ModalRoute.isCurrentOf(context) ?? true),
                child: Image.asset(
                  'assets/hero/welcome.webp',
                  semanticLabel: 'Lat pulldown from behind, back muscles working',
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 120,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [c.bg.withValues(alpha: 0), c.bg],
                    stops: const [0, 0.74],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
