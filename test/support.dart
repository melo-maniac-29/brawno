import 'dart:io';

import 'package:fit_app/src/rust/api/store.dart';
import 'package:fit_app/src/rust/frb_generated.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

late Directory _folder;

/// Path of the current test's data file.
String get storePath => '${_folder.path}/data.db';

/// Gives every test in this file the real core with the shipped exercises and an empty data file.
/// ./check builds the library first.
void useRealStore() {
  late String catalog, kinds, common;
  setUpAll(() async {
    final name = Platform.isMacOS ? 'librust_lib_fit_app.dylib' : 'librust_lib_fit_app.so';
    await RustLib.init(externalLibrary: ExternalLibrary.open('rust/target/debug/$name'));
    catalog = await File('assets/catalog.json').readAsString();
    kinds = await File('assets/kinds.json').readAsString();
    common = await File('assets/common.json').readAsString();
  });
  setUp(() async {
    _folder = await Directory.systemTemp.createTemp('store_test');
    await openStore(path: storePath);
    await syncCatalog(catalogJson: catalog, kindsJson: kinds, commonJson: common);
  });
  tearDown(() => _folder.delete(recursive: true));
}

extension RealStoreTester on WidgetTester {
  /// Shows [page] on a phone-sized screen.
  Future<void> show(Widget page, {double textScale = 1, bool dark = true}) async {
    view
      ..physicalSize = const Size(360, 780)
      ..devicePixelRatio = 1;
    platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(view.reset);
    addTearDown(platformDispatcher.clearTextScaleFactorTestValue);
    await pumpWidget(MaterialApp(theme: dark ? AppTheme.dark : AppTheme.light, home: page));
    await answer();
  }

  /// Lets real calls into the core finish, then draws. Widget tests stop real time otherwise.
  Future<void> answer() async {
    for (var i = 0; i < 5; i++) {
      await runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await pump(const Duration(milliseconds: 100));
    }
  }
}
