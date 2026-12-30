import 'dart:io';

import 'package:fit_app/app.dart';
import 'package:fit_app/library/clip_store.dart';
import 'package:fit_app/src/rust/api/store.dart' as api;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' as core;
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/you/licences.dart';
import 'package:fit_app/you/settings_page.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';
import 'you_data.dart';

void main() {
  useRealStore();

  late Directory downloads;
  setUpAll(() {
    downloads = Directory.systemTemp.createTempSync('clips');
    clips = ClipStore(downloads, {
      'files': {'clips/a.bin': <String, Object>{}},
    });
  });
  tearDownAll(() => downloads.deleteSync(recursive: true));
  setUp(() async {
    settings.value = await api.settings();
    themeMode.value = ThemeMode.system;
  });

  Future<core.Settings> reopened(WidgetTester tester) => tester.core(() async {
    await api.openStore(path: storePath);
    return api.settings();
  });

  testWidgets('each setting survives reopening the data file', (tester) async {
    await tester.show(const SettingsPage());
    await tester.tapAndAnswer(find.text('Dark'));
    expect((await reopened(tester)).theme, core.Theme.dark);
    expect(themeMode.value, ThemeMode.dark);

    await tester.tapAndAnswer(find.text('lb'));
    expect((await reopened(tester)).pounds, isTrue);
    await tester.tapAndAnswer(find.text('miles'));
    expect((await reopened(tester)).miles, isTrue);
    await tester.tapAndAnswer(find.text('Female'));
    expect((await reopened(tester)).femaleBody, isTrue);
    await tester.tapAndAnswer(find.text('Keep screen on'));
    expect((await reopened(tester)).keepAwake, isFalse);

    await tester.tapAndAnswer(find.text('Rest between sets'));
    await tester.tapAndAnswer(find.text('2:00'));
    final kept = await reopened(tester);
    // A map is equal only to itself, so it is looked at apart.
    expect(kept.weightSteps, isEmpty);
    expect(
      kept.change(weightSteps: const {}),
      const core.Settings(
        theme: core.Theme.dark,
        pounds: true,
        miles: true,
        restS: 120,
        keepAwake: false,
        femaleBody: true,
        welcomed: false,
        noAlerts: false,
        weightSteps: {},
      ),
    );
    expect(find.text('2:00'), findsOneWidget);
  });

  testWidgets('clear downloads says how much, asks, and removes the files', (tester) async {
    final file = File('${downloads.path}/clips/a.bin');
    await tester.core(() async {
      await file.create(recursive: true);
      await file.writeAsBytes(List.filled(2500000, 0));
    });
    await tester.show(const SettingsPage());
    await tester.scrollUntilVisible(find.text('Clear downloads'), 100, scrollable: find.byType(Scrollable).first);
    expect(find.text('2.5 MB on this phone'), findsOneWidget);
    await tester.tapAndAnswer(find.text('Clear downloads'));
    await tester.tapAndAnswer(find.text('Keep them'));
    expect(file.existsSync(), isTrue);
    await tester.tapAndAnswer(find.text('Clear downloads'));
    await tester.tapAndAnswer(find.text('Clear'));
    expect(file.existsSync(), isFalse);
    expect(find.text('Nothing downloaded'), findsOneWidget);
  });

  testWidgets('licences list the player and the gym3d exercise data', (tester) async {
    addLicences();
    addLicences();
    final all = await tester.core(() => LicenseRegistry.licenses.toList());
    String textFor(String name) =>
        all.where((l) => l.packages.contains(name)).expand((l) => l.paragraphs).map((p) => p.text).join(' ');
    expect(textFor('gym3d (exercise equipment)'), contains('Copyright (c) 2026 devteamdrew'));
    expect(textFor('3D exercises and player'), contains('Mustafa Cihat Aykaş'));
    expect(all.where((l) => l.packages.contains('gym3d (exercise equipment)')), hasLength(1));
  });

  test('the shown version is the one being built', () {
    expect(File('pubspec.yaml').readAsStringSync(), contains('version: $appVersion+'));
  });

  testWidgets('no overflow with 200% text in both themes, and targets are big enough', (tester) async {
    for (final dark in [true, false]) {
      await tester.show(const SettingsPage(), textScale: 2, dark: dark);
      expect(tester.takeException(), isNull);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -900));
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(find.text('Rest between sets'), -100, scrollable: find.byType(Scrollable).first);
      await tester.tapAndAnswer(find.text('Rest between sets'));
      expect(tester.takeException(), isNull);
      await tester.binding.handlePopRoute();
      await tester.answer();
    }
    await tester.show(const SettingsPage());
    final handle = tester.ensureSemantics();
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });
}
