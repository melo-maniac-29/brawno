import 'dart:io';

import 'package:fit_app/library/how.dart';
import 'package:fit_app/src/rust/api/store.dart';
import 'package:fit_app/src/rust/frb_generated.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Knows when the core still has to answer.
class _CountingHandler extends BaseHandler {
  final waiting = <Object>{};

  @override
  Future<S> executeNormal<S, E extends Object>(NormalTask<S, E> task) {
    final asked = Object();
    waiting.add(asked);
    return super.executeNormal(task).whenComplete(() => waiting.remove(asked));
  }
}

final _core = _CountingHandler();
late Directory _folder;

/// Path of the current test's data file.
String get storePath => '${_folder.path}/data.db';

/// Gives every test in this file the real core with the shipped exercises and an empty data file.
/// ./check builds the library first.
void useRealStore() {
  late String catalog, kinds, common;
  setUpAll(() async {
    useHowTexts(await File('assets/how.json').readAsString());
    final name = Platform.isMacOS ? 'librust_lib_fit_app.dylib' : 'librust_lib_fit_app.so';
    await RustLib.init(handler: _core, externalLibrary: ExternalLibrary.open('rust/target/debug/$name'));
    catalog = await File('assets/catalog.json').readAsString();
    kinds = await File('assets/kinds.json').readAsString();
    common = await File('assets/common.json').readAsString();
  });
  setUp(() async {
    // The end of a question is never heard once its test is over, and every later test would wait for it.
    _core.waiting.clear();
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
    // A busy computer needs longer. An answer may lead to the next question or close a page, which takes six
    // turns to leave, so some quiet turns must follow.
    for (var quiet = 0, turns = 0; quiet < 7 && turns < 250; turns++) {
      quiet = _core.waiting.isEmpty ? quiet + 1 : 0;
      await runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await pump(const Duration(milliseconds: 100));
    }
  }
}
