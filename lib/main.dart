import 'dart:async';
import 'dart:math';

import 'package:fit_app/meet/alerts.dart';
import 'package:fit_app/meet/meet.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/workout/running_bar.dart';
import 'package:fit_app/app.dart';
import 'package:fit_app/coach/coach.dart';
import 'package:fit_app/first/welcome_page.dart';
import 'package:fit_app/library/exercises_tab.dart';
import 'package:fit_app/online/gate_page.dart';
import 'package:fit_app/online/links.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/platform.dart';
import 'package:fit_app/online/push.dart';
import 'package:fit_app/online/profile_page.dart' show refreshAccount;
import 'package:fit_app/online/shown.dart';
import 'package:fit_app/plans/open_plan.dart';
import 'package:fit_app/plans/plans_tab.dart';
import 'package:fit_app/progress/drive_start.dart';
import 'package:fit_app/src/rust/frb_generated.dart';
import 'package:fit_app/team/beside.dart';
import 'package:fit_app/team/session.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/files.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/open_workout.dart';
import 'package:fit_app/week/today_page.dart';
import 'package:fit_app/you/you_tab.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await RustLib.init();
  await startApp();
  await live.load();
  online = configuredOnline();
  await online?.load();
  if (online case final part?) {
    // "Has just finished a set" is said for 6 seconds.
    await (team = TeamSession(part, newsFor: const Duration(seconds: 6))).load();
    beside = Beside(team!);
    meets = Meets(part, alerts: NotificationMeetAlerts(), now: () => DateTime.fromMillisecondsSinceEpoch(live.now()));
    await meets!.load();
    push = await configuredPush(
      part,
      onMessage: () {
        unawaited(meets?.sync(force: true));
        unawaited(coaching?.sync(pull: true));
      },
    );
    meets!.onInbox = push?.phone.known;
  }
  await startCoaching();
  unawaited(startDriveBackup());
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

/// In the order of [HomeTab].
const _tabs = [
  ('Today', Icons.wb_sunny_outlined),
  ('Plans', Icons.list_alt_outlined),
  ('Exercises', Icons.fitness_center),
  ('You', Icons.person_outline),
];
const _pages = [TodayPage(), PlansTab(), ExercisesTab(), YouTab()];

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  /// The tabs visited, which stay as they were left. The others are not built yet.
  final _seen = <int>{};

  /// Nothing opens over the sign-in page: no plan, no workout.
  bool get _locked => online?.locked ?? false;
  var _wasLocked = false;

  /// Changes that waited for the internet are tried again on coming back.
  AppLifecycleListener? _lifecycle;

  @override
  void initState() {
    super.initState();
    homeTab.value = HomeTab.today.index;
    searchingExercises.value = false;
    // A plan another app sends, whether it started this one or found it running.
    onFileReceived(_receive);
    WidgetsBinding.instance.addPostFrameCallback((_) => _receive());
    _wasLocked = _locked;
    WidgetsBinding.instance.addPostFrameCallback((_) => _resume());
    if (online case final part?) {
      _lifecycle = AppLifecycleListener(
        onResume: () {
          part.flush();
          unawaited(meets?.sync());
          _askAfresh(part);
        },
        onHide: () {
          unawaited(beside?.leaveNow());
          team?.inView = false;
        },
        onShow: () => team?.inView = true,
      );
      // What waited since last time. Nothing waits for it.
      unawaited(part.flush());
      unawaited(meets?.sync());
      _askAfresh(part);
      // A workout finished or a plan changed may change what is shown of this week.
      dataChanged.addListener(_show);
      // Signing in is heard of here, to ask who that is and to let the tabs in.
      part.addListener(_account);
      _asked = part.accountId;
      coaching?.addListener(_tell);
      WidgetsBinding.instance.addPostFrameCallback((_) => _tell());
      onLinkReceived(_link);
      WidgetsBinding.instance.addPostFrameCallback((_) => _link());
    }
  }

  String? _asked;
  int? _askedAt;

  /// Coming back between two sets brings no news, and each question is one of the service's day:
  /// who one is, and what a trainer or client has sent, is asked at most this often. What waits to
  /// be sent goes every time.
  static const _askEvery = Duration(minutes: 5);

  void _askAfresh(Online part) {
    final now = live.now(), last = _askedAt;
    final due = last == null || now < last || now - last >= _askEvery.inMilliseconds;
    if (due) {
      _askedAt = now;
      // Someone with no profile has nothing to hear of: they are only counted, once a week.
      if (!part.nameless) unawaited(refreshAccount(part, _now()));
      unawaited(push?.sync());
    }
    unawaited(part.countOpen());
    unawaited(coaching?.sync(pull: due));
  }

  /// Android may have closed the app in the middle of a workout.
  void _resume() {
    if (mounted && !_locked && live.recent) openWorkout(context);
  }

  DateTime _now() => DateTime.fromMillisecondsSinceEpoch(live.now());

  void _account() {
    final part = online;
    if (part == null) return;
    if (_wasLocked && !part.locked) {
      // What waited behind the sign-in page opens now.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _resume();
        _receive();
        _link();
      });
    }
    _wasLocked = part.locked;
    if (part.accountId == _asked) return;
    _asked = part.accountId;
    unawaited(meets?.sync(force: true));
    unawaited(push?.sync());
    unawaited(refreshAccount(part, _now()));
    unawaited(part.countOpen());
  }

  void _show() {
    if (online case final part?) unawaited(refreshShown(part, _now()));
  }

  /// Says once that changes of clients' plans were lost with the session.
  void _tell() {
    final part = coaching;
    if (!mounted || part == null || !part.lost) return;
    part.told();
    unawaited(
      openSheet<void>(
        context,
        (context) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(lostWords, style: AppType.text),
              ),
              BigButton('Close', () => Navigator.pop(context)),
            ],
          ),
        ),
      ),
    );
  }

  void _link() {
    if (mounted && !_locked) openSharedPlan(context);
  }

  @override
  void dispose() {
    onFileReceived(null);
    coaching?.removeListener(_tell);
    if (online != null) onLinkReceived(null);
    dataChanged.removeListener(_show);
    online?.removeListener(_account);
    _lifecycle?.dispose();
    super.dispose();
  }

  void _receive() {
    if (mounted && !_locked) openReceivedPlan(context);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([settings, online]),
    builder: (context, _) => !settings.value.welcomed
        ? const WelcomePage()
        : _locked
        ? const GatePage()
        : _tabbed(context),
  );

  Widget _tabbed(BuildContext context) => Scaffold(
    // Today and You begin with a sky, which goes up behind the status bar by itself.
    body: SafeArea(
      top: false,
      bottom: false,
      child: ValueListenableBuilder(
        valueListenable: homeTab,
        builder: (context, tab, _) {
          _seen.add(tab);
          return IndexedStack(
            index: tab,
            sizing: StackFit.expand,
            children: [
              // Nothing on a hidden tab should keep moving.
              for (final (i, page) in _pages.indexed)
                if (_seen.contains(i))
                  TickerMode(
                    enabled: i == tab,
                    child: i == HomeTab.today.index || i == HomeTab.you.index
                        ? page
                        : SafeArea(bottom: false, child: page),
                  )
                else
                  const SizedBox(),
            ],
          );
        },
      ),
    ),
    bottomNavigationBar: ListenableBuilder(
      listenable: Listenable.merge([homeTab, searchingExercises]),
      builder: (context, _) {
        final tab = homeTab.value;
        if (tab == HomeTab.exercises.index && searchingExercises.value) return const SizedBox.shrink();
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Today has its own, larger way back into a running workout.
            if (tab != HomeTab.today.index) const RunningBar(),
            TabNav(current: tab, onSelect: (tab) => homeTab.value = tab),
          ],
        );
      },
    ),
  );
}

/// An icon over its name for each tab, the current one in ink.
class TabNav extends StatelessWidget {
  const TabNav({super.key, required this.current, required this.onSelect});
  final int current;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final label = Theme.of(context).textTheme.labelMedium!;
    final scaler = MediaQuery.textScalerOf(context);
    // Large words shrink to fit, all four alike.
    double fit(double room) {
      final style = DefaultTextStyle.of(context).style.merge(label.copyWith(fontWeight: FontWeight.w600));
      var widest = 0.0;
      for (final (name, _) in _tabs) {
        final painter = TextPainter(
          text: TextSpan(text: name, style: style),
          textDirection: TextDirection.ltr,
          textScaler: scaler,
        )..layout();
        widest = max(widest, painter.width);
        painter.dispose();
      }
      return min(1, room / widest);
    }

    return DecoratedBox(
      decoration: BoxDecoration(color: c.bg),
      child: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, size) {
            final shrunk = fit(size.maxWidth / _tabs.length - 9);
            final words = TextScaler.linear(scaler.scale(label.fontSize!) / label.fontSize! * shrunk);
            return Row(
              children: [
                for (final (i, (name, icon)) in _tabs.indexed)
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: i == current,
                      child: InkWell(
                        onTap: () => onSelect(i),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 72, minWidth: double.infinity),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              spacing: 4,
                              children: [
                                // The one in use stands on an orange pill.
                                DecoratedBox(
                                  decoration: ShapeDecoration(
                                    color: i == current ? c.hot : null,
                                    shape: const StadiumBorder(),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
                                    child: Icon(icon, color: i == current ? c.onHot : c.dim),
                                  ),
                                ),
                                Text(
                                  name,
                                  maxLines: 1,
                                  softWrap: false,
                                  textScaler: words,
                                  style: i == current
                                      ? label.copyWith(fontWeight: FontWeight.w600)
                                      : label.copyWith(color: c.dim),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
