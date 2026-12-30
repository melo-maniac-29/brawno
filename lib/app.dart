import 'dart:convert';
import 'dart:io';

import 'package:fit_app/library/how.dart';
import 'package:fit_app/first/units.dart';
import 'package:fit_app/library/clip_store.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' as core;
import 'package:fit_app/ui/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' show NavigatorState, ThemeMode;
import 'package:path_provider/path_provider.dart';

/// The saved settings. Change them only through [changeSettings].
final settings = ValueNotifier(
  const core.Settings(
    theme: core.Theme.system,
    pounds: false,
    miles: false,
    restS: 90,
    keepAwake: true,
    femaleBody: false,
    welcomed: false,
    noAlerts: false,
    weightSteps: {},
  ),
);

/// While the exercises are searched the tabs make room.
final searchingExercises = ValueNotifier(false);

/// Which tab is shown.
final homeTab = ValueNotifier(0);

/// The tabs, in order.
enum HomeTab { today, plans, exercises, you }

/// The parts of the Plans tab: shipped weeks, one-day workouts, and the person's own.
enum PlansPart { week, day, mine }

final plansPart = ValueNotifier(PlansPart.week);

/// Goes up whenever routines, workouts or exercises were changed, so open lists load again.
final dataChanged = ValueNotifier(0);

/// The downloaded 3D files.
late final ClipStore clips;

Future<void> changeSettings(core.Settings changed) async {
  _use(await store.saveSettings(settings: changed));
}

/// Reads the settings again after the core changed them itself, as it does when the welcome is over.
Future<void> reloadSettings() async => _use(await store.settings());

/// Ends the first time in the app, or any other set of pages, on the Today tab, or on [tab].
Future<void> goHome(NavigatorState navigator, {HomeTab tab = HomeTab.today}) async {
  dataChanged.value++;
  await reloadSettings();
  homeTab.value = tab.index;
  navigator.popUntil((route) => route.isFirst);
}

extension SettingsChange on core.Settings {
  /// A copy with some choices changed.
  core.Settings change({
    core.Theme? theme,
    bool? pounds,
    bool? miles,
    int? restS,
    bool? keepAwake,
    bool? femaleBody,
    bool? welcomed,
    bool? noAlerts,
    Map<String, int>? weightSteps,
  }) => core.Settings(
    theme: theme ?? this.theme,
    pounds: pounds ?? this.pounds,
    miles: miles ?? this.miles,
    restS: restS ?? this.restS,
    keepAwake: keepAwake ?? this.keepAwake,
    femaleBody: femaleBody ?? this.femaleBody,
    welcomed: welcomed ?? this.welcomed,
    noAlerts: noAlerts ?? this.noAlerts,
    weightSteps: weightSteps ?? this.weightSteps,
  );
}

void _use(core.Settings saved) {
  settings.value = saved;
  themeMode.value = switch (saved.theme) {
    core.Theme.system => ThemeMode.system,
    core.Theme.dark => ThemeMode.dark,
    core.Theme.light => ThemeMode.light,
  };
}

/// Where the phone is from. The SIM knows best: many people use English (US) anywhere in the world.
Future<String?> _country() async {
  final sim = await const MethodChannel('phone').invokeMethod<String>('simCountry');
  return sim == null || sim.isEmpty ? PlatformDispatcher.instance.locale.countryCode : sim.toUpperCase();
}

/// Opens the data file, refreshes the shipped exercises and loads the settings.
Future<void> startApp() async {
  final folder = (await getApplicationSupportDirectory()).path;
  await store.openStore(path: '$folder/brawno.db');
  final (catalog, kinds, common, manifest, how) = await (
    rootBundle.loadString('assets/catalog.json'),
    rootBundle.loadString('assets/kinds.json'),
    rootBundle.loadString('assets/common.json'),
    rootBundle.loadString('assets/manifest.json'),
    rootBundle.loadString('assets/how.json'),
  ).wait;
  useHowTexts(how);
  await store.syncCatalog(catalogJson: catalog, kindsJson: kinds, commonJson: common);
  clips = ClipStore(Directory('$folder/clips'), jsonDecode(manifest) as Map<String, dynamic>);
  // The region picks the units only until there are settings to keep.
  final units = unitsFor(await _country());
  _use(await store.firstSettings(pounds: units.pounds, miles: units.miles));
}
