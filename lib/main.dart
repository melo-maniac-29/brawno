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
import 'package:fit_app/online/gate_page.dart';
import 'package:fit_app/online/links.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/people_page.dart';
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
import 'package:fit_app/workout/rest_alert.dart';
import 'package:fit_app/week/today_page.dart';
import 'package:fit_app/you/training_alert.dart';
import 'package:fit_app/you/you_tab.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await RustLib.init();
  await startApp();
  await live.load();
  onRestAction(live.load);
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
  startTrainingAlerts();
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
const _tabs = {
  HomeTab.today: ('Today', Glyphs.today, TodayPage()),
  HomeTab.plans: ('Plans', Glyphs.plans, PlansTab()),
  HomeTab.friends: ('Friends', Glyphs.friends, FriendsTab()),
  HomeTab.you: ('You', Glyphs.you, YouTab()),
};

/// Without online features, and under 18, there is no Friends tab at all.
List<HomeTab> _shown() => [
  for (final tab in HomeTab.values)
    if (tab != HomeTab.friends || (online?.adult ?? false)) tab,
];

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

  Widget _tabbed(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([homeTab, ?online, ?meets]),
    builder: (context, _) {
      final shown = _shown();
      var tab = HomeTab.values[homeTab.value];
      if (!shown.contains(tab)) tab = HomeTab.today;
      _seen.add(tab.index);
      return Scaffold(
        body: SafeArea(
          bottom: false,
          child: IndexedStack(
            index: tab.index,
            sizing: StackFit.expand,
            children: [
              // Nothing on a hidden tab should keep moving.
              for (final i in HomeTab.values)
                if (_seen.contains(i.index) && shown.contains(i))
                  TickerMode(enabled: i == tab, child: _tabs[i]!.$3)
                else
                  const SizedBox(),
            ],
          ),
        ),
        bottomNavigationBar: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Today has its own, larger way back into a running workout.
            if (tab != HomeTab.today) const RunningBar(),
            TabNav(
              tabs: shown,
              current: tab,
              onSelect: (tab) => homeTab.value = tab.index,
              waiting: shown.contains(HomeTab.friends) && FriendsTab.waits(),
            ),
          ],
        ),
      );
    },
  );
}

/// An icon over its name for each tab, the current one in ink with a heavier line.
class TabNav extends StatelessWidget {
  const TabNav({super.key, required this.tabs, required this.current, required this.onSelect, this.waiting = false});
  final List<HomeTab> tabs;
  final HomeTab current;
  final ValueChanged<HomeTab> onSelect;

  /// A dot on Friends: something there waits for an answer.
  final bool waiting;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final label = Theme.of(context).textTheme.labelMedium!;
    final scaler = MediaQuery.textScalerOf(context);
    TextStyle on(bool current) => current
        ? label.copyWith(fontWeight: FontWeight.w600, fontVariations: const [FontVariation('wght', 600)])
        : label.copyWith(color: c.dim);
    // Large words shrink to fit, all alike.
    double fit(double room) {
      final style = DefaultTextStyle.of(context).style.merge(on(true));
      var widest = 0.0;
      for (final tab in tabs) {
        final (name, _, _) = _tabs[tab]!;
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
      decoration: BoxDecoration(
        color: c.bg,
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: LayoutBuilder(
            builder: (context, size) {
              final shrunk = fit(size.maxWidth / tabs.length - 4);
              final words = TextScaler.linear(scaler.scale(label.fontSize!) / label.fontSize! * shrunk);
              return Row(
                children: [
                  for (final (i, (name, icon, _)) in [for (final tab in tabs) (tab, _tabs[tab]!)])
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: i == current,
                        child: InkWell(
                          onTap: () => onSelect(i),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 52, minWidth: double.infinity),
                            child: Padding(
                              padding: const EdgeInsets.only(top: 8, bottom: 1),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                spacing: 3,
                                children: [
                                  Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      Glyph(icon, stroke: i == current ? 2 : 1.6, color: i == current ? c.ink : c.dim),
                                      if (waiting && i == HomeTab.friends)
                                        Positioned(
                                          top: -2,
                                          right: -4,
                                          child: SizedBox.square(
                                            dimension: 8,
                                            child: DecoratedBox(
                                              decoration: ShapeDecoration(color: c.hot, shape: const CircleBorder()),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  Text(
                                    name,
                                    semanticsLabel: waiting && i == HomeTab.friends ? '$name, something waits' : null,
                                    maxLines: 1,
                                    softWrap: false,
                                    textScaler: words,
                                    style: on(i == current),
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
      ),
    );
  }
}
