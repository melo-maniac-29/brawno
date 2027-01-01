import 'dart:io';

import 'package:fit_app/app.dart';
import 'package:fit_app/library/clip_store.dart';
import 'package:fit_app/src/rust/api/store.dart' as api;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' as core;
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/you/licences.dart';
import 'package:fit_app/you/licences_page.dart';
import 'package:fit_app/you/settings_page.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support.dart';
import '../you_data.dart';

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
    Future<void> set(String row, String value) async {
      await tester.scrollUntilVisible(find.text(row), 80, scrollable: find.byType(Scrollable).first);
      await tester.tapAndAnswer(find.text(row));
      await tester.tapAndAnswer(find.text(value).last);
    }

    // All three looks are on the page itself, one tap each.
    await tester.scrollUntilVisible(find.text('Dark'), 80, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text('Dark'));
    await tester.pumpAndSettle();
    for (final look in ['As the phone', 'Light', 'Dark']) {
      expect(find.text(look), findsOneWidget);
    }
    await tester.tapAndAnswer(find.text('Dark'));
    expect((await reopened(tester)).theme, core.Theme.dark);
    expect(themeMode.value, ThemeMode.dark);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Dark')),
      isSemantics(isSelected: true),
      reason: 'the look shown is the one in use',
    );

    await tester.drag(find.byType(Scrollable).first, const Offset(0, 2000));
    await tester.pumpAndSettle();
    await set('Weights in', 'lb');
    expect((await reopened(tester)).pounds, isTrue);
    await set('Distances in', 'miles');
    expect((await reopened(tester)).miles, isTrue);
    await set('Figure', 'Woman');
    expect((await reopened(tester)).femaleBody, isTrue);
    await tester.scrollUntilVisible(
      find.text('Screen stays on while I train'),
      -80,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Screen stays on while I train'));
    await tester.pumpAndSettle();
    await tester.tapAndAnswer(find.text('Screen stays on while I train'));
    expect((await reopened(tester)).keepAwake, isFalse);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 2000));
    await tester.pumpAndSettle();
    await set('Rest between sets', '2:00');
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

  testWidgets('the saved movements say how much, and are deleted only after asking', (tester) async {
    final file = File('${downloads.path}/clips/a.bin');
    await tester.core(() async {
      await file.create(recursive: true);
      await file.writeAsBytes(List.filled(2500000, 0));
    });
    await tester.show(const SettingsPage());
    Future<void> row() =>
        tester.scrollUntilVisible(find.text('Saved movements'), 80, scrollable: find.byType(Scrollable).first);
    await row();
    expect(find.text('2.5 MB'), findsOneWidget);
    await tester.tapAndAnswer(find.text('Saved movements'));
    expect(find.text('They load again with internet.'), findsOneWidget);
    await tester.tapAndAnswer(find.text('Keep them'));
    expect(file.existsSync(), isTrue);
    await tester.tapAndAnswer(find.text('Saved movements'));
    await tester.tapAndAnswer(find.text('Delete'));
    expect(file.existsSync(), isFalse);
    await row();
    expect(find.text('None'), findsOneWidget);
    await tester.tapAndAnswer(find.text('Saved movements'));
    expect(find.text('Delete saved movements?'), findsNothing, reason: 'nothing to delete, so no button');
  });

  testWidgets('backup is first, says where the workouts are, and keeps every way to save them', (tester) async {
    await tester.show(const SettingsPage());
    expect(find.text('Never'), findsOneWidget);
    expect(find.text('Your workouts are only on this phone.'), findsOneWidget);
    for (final row in ['Make a backup file', 'A table of all sets', 'Bring a backup back']) {
      expect(find.text(row), findsOneWidget);
    }
    expect(tester.getTopLeft(find.text('Backup')).dy, lessThan(tester.getTopLeft(find.text('Workouts')).dy));
  });

  testWidgets('privacy opens from the app itself, and says what the file says', (tester) async {
    await tester.show(const SettingsPage());
    await tester.scrollUntilVisible(find.text('Privacy'), 80, scrollable: find.byType(Scrollable).first);
    await tester.tapAndAnswer(find.text('Privacy'));
    expect(find.text('What stays on your phone', skipOffstage: false), findsOneWidget);
    expect(find.textContaining('**', findRichText: true), findsNothing);
    expect(find.textContaining('](', findRichText: true), findsNothing);
  });

  testWidgets('it says that no coach has checked the plans', (tester) async {
    await tester.show(const SettingsPage());
    final words = find.textContaining('No coach has checked them.', findRichText: true);
    await tester.scrollUntilVisible(words, 100, scrollable: find.byType(Scrollable).first);
    expect(words, findsOneWidget);
  });

  testWidgets('every licence is in the list, and its text on the next page', (tester) async {
    addLicences();
    final names = await tester.core(
      () async => {for (final l in await LicenseRegistry.licenses.toList()) ...l.packages},
    );
    await tester.show(const LicencesPage());
    // The texts are read from the app's files, which takes real time.
    for (var i = 0; i < 100 && find.byType(Scrollable).evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    for (final name in ['gym3d (exercise equipment)', 'Bricolage Grotesque (font)']) {
      expect(names, contains(name));
    }
    final list = find.byType(Scrollable).first;
    final seen = <String>[];
    for (var turns = 0; turns < 300; turns++) {
      for (final text in tester.widgetList<Text>(find.descendant(of: list, matching: find.byType(Text)))) {
        if (!seen.contains(text.data)) seen.add(text.data!);
      }
      final at = tester.state<ScrollableState>(list).position;
      if (at.pixels >= at.maxScrollExtent) break;
      await tester.drag(list, const Offset(0, -300));
      await tester.pump();
    }
    expect(names.difference(seen.toSet()), isEmpty);
    expect(seen.length, names.length + 1, reason: 'each once, under the title');
    await tester.tapAndAnswer(find.text(seen.last));
    expect(find.byType(LicenceTextPage), findsOneWidget);
  });

  testWidgets('licences list the player and the gym3d exercise data', (tester) async {
    addLicences();
    addLicences();
    final all = await tester.core(() => LicenseRegistry.licenses.toList());
    String textFor(String name) =>
        all.where((l) => l.packages.contains(name)).expand((l) => l.paragraphs).map((p) => p.text).join(' ');
    expect(textFor('gym3d (exercise equipment)'), contains('Copyright (c) 2026 devteamdrew'));
    expect(textFor('3D exercises and player, and the figure of the avatar'), contains('Mustafa Cihat Aykaş'));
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
