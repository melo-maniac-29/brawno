import 'package:fit_app/workout/running_bar.dart';
import 'package:fit_app/app.dart';
import 'package:fit_app/first/welcome_page.dart';
import 'package:fit_app/library/library_tab.dart';
import 'package:fit_app/plans/open_plan.dart';
import 'package:fit_app/src/rust/frb_generated.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/files.dart';
import 'package:fit_app/ui/shapes.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/workout_tab.dart';
import 'package:fit_app/you/you_tab.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Hanken Grotesk'], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  await RustLib.init();
  await startApp();
  await live.load();
  runApp(const FitApp());
}

class FitApp extends StatelessWidget {
  const FitApp({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: themeMode,
    builder: (context, mode, _) => MaterialApp(
      title: 'Brawno',
      localizationsDelegates: const [weekStartLocalizations],
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: mode,
      builder: (context, child) => AnnotatedRegion(value: _systemBars(context), child: child!),
      home: const Shell(),
    ),
  );

  static SystemUiOverlayStyle _systemBars(BuildContext context) {
    final bg = context.colors.bg;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final icons = dark ? Brightness.light : Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarBrightness: Theme.of(context).brightness,
      statusBarIconBrightness: icons,
      systemNavigationBarColor: bg,
      systemNavigationBarDividerColor: bg,
      systemNavigationBarIconBrightness: icons,
      systemNavigationBarContrastEnforced: false,
    );
  }
}

const _tabs = ['Workout', 'Library', 'You'];
const _pages = [WorkoutTab(), LibraryTab(), YouTab()];

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  @override
  void initState() {
    super.initState();
    homeTab.value = 0;
    // A plan another app sends, whether it started this one or found it running.
    onFileReceived(_receive);
    WidgetsBinding.instance.addPostFrameCallback((_) => _receive());
  }

  @override
  void dispose() {
    onFileReceived(null);
    super.dispose();
  }

  void _receive() {
    if (mounted) openReceivedPlan(context);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: settings,
    builder: (context, saved, _) => saved.welcomed ? _tabbed(context) : const WelcomePage(),
  );

  Widget _tabbed(BuildContext context) => Scaffold(
    body: SafeArea(
      bottom: false,
      child: ValueListenableBuilder(
        valueListenable: homeTab,
        builder: (context, tab, _) => IndexedStack(
          index: tab,
          sizing: StackFit.expand,
          children: [
            // Nothing on a hidden tab should keep moving.
            for (final (i, page) in _pages.indexed) TickerMode(enabled: i == tab, child: page),
          ],
        ),
      ),
    ),
    bottomNavigationBar: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const RunningBar(),
        ValueListenableBuilder(
          valueListenable: homeTab,
          builder: (context, tab, _) => TabNav(current: tab, onSelect: (tab) => homeTab.value = tab),
        ),
      ],
    ),
  );
}

/// Text labels with a bar over the current one.
class TabNav extends StatelessWidget {
  const TabNav({super.key, required this.current, required this.onSelect});
  final int current;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final label = Theme.of(context).textTheme.bodyMedium!;
    return ColoredBox(
      color: c.bg,
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            for (final (i, tab) in _tabs.indexed)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: i == current,
                  child: InkWell(
                    onTap: () => onSelect(i),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        if (i == current)
                          Positioned(
                            bottom: 12,
                            left: 0,
                            right: 0,
                            child: FractionallySizedBox(
                              widthFactor: 0.2,
                              child: DecoratedBox(
                                decoration: ShapeDecoration(
                                  color: c.ink,
                                  shape: const SlantBorder(radius: 0, lean: 0.56),
                                ),
                                child: const SizedBox(height: 3),
                              ),
                            ),
                          ),
                        ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 72, minWidth: double.infinity),
                          child: Center(
                            heightFactor: 1,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 20),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  tab,
                                  style: i == current
                                      ? label.copyWith(fontWeight: FontWeight.w700)
                                      : label.copyWith(color: c.dim),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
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
