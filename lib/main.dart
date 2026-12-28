import 'package:fit_app/src/rust/api/store.dart';
import 'package:fit_app/src/rust/frb_generated.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Hanken Grotesk'], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  await RustLib.init();
  await openStore(path: '${(await getApplicationSupportDirectory()).path}/brawno.db');
  final (catalog, kinds) = await (
    rootBundle.loadString('assets/catalog.json'),
    rootBundle.loadString('assets/kinds.json'),
  ).wait;
  await syncCatalog(catalogJson: catalog, kindsJson: kinds);
  runApp(const FitApp());
}

class FitApp extends StatelessWidget {
  const FitApp({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: themeMode,
    builder: (context, mode, _) => MaterialApp(
      title: 'Brawno',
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

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  var _tab = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      bottom: false,
      child: IndexedStack(
        index: _tab,
        sizing: StackFit.expand,
        children: [
          // Nothing on a hidden tab should keep moving.
          for (final (i, tab) in _tabs.indexed) TickerMode(enabled: i == _tab, child: _Page(tab)),
        ],
      ),
    ),
    bottomNavigationBar: TabNav(current: _tab, onSelect: (tab) => setState(() => _tab = tab)),
  );
}

/// Stands in for a tab until its screen is built.
class _Page extends StatelessWidget {
  const _Page(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topLeft,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Text(title, style: Theme.of(context).textTheme.titleMedium),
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
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.line)),
      ),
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
                            top: 0,
                            left: 0,
                            right: 0,
                            child: FractionallySizedBox(
                              widthFactor: 0.36,
                              child: ColoredBox(color: c.ink, child: const SizedBox(height: 3)),
                            ),
                          ),
                        ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 64, minWidth: double.infinity),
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
