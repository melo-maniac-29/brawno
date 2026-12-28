import 'dart:convert';
import 'dart:io';

import 'package:fit_app/library/clip_store.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' as core;
import 'package:fit_app/ui/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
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
  ),
);

/// Goes up whenever routines, workouts or exercises were changed, so open lists load again.
final dataChanged = ValueNotifier(0);

/// The downloaded 3D files.
late final ClipStore clips;

Future<void> changeSettings(core.Settings changed) async {
  await store.saveSettings(settings: changed);
  _use(changed);
}

void _use(core.Settings saved) {
  settings.value = saved;
  themeMode.value = switch (saved.theme) {
    core.Theme.system => ThemeMode.system,
    core.Theme.dark => ThemeMode.dark,
    core.Theme.light => ThemeMode.light,
  };
}

/// Opens the data file, refreshes the shipped exercises and loads the settings.
Future<void> startApp() async {
  final folder = (await getApplicationSupportDirectory()).path;
  await store.openStore(path: '$folder/brawno.db');
  final (catalog, kinds, manifest) = await (
    rootBundle.loadString('assets/catalog.json'),
    rootBundle.loadString('assets/kinds.json'),
    rootBundle.loadString('assets/manifest.json'),
  ).wait;
  await store.syncCatalog(catalogJson: catalog, kindsJson: kinds);
  clips = ClipStore(Directory('$folder/clips'), jsonDecode(manifest) as Map<String, dynamic>);
  _use(await store.settings());
}
