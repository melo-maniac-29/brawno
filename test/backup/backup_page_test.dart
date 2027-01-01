import 'dart:io';

import 'package:fit_app/app.dart';
import 'package:fit_app/first/welcome_page.dart';
import 'package:fit_app/backup/backup.dart';
import 'package:fit_app/backup/backup_page.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' show Week;
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../live_support.dart';
import '../progress_data.dart';
import '../support.dart';
import '../you_data.dart';

void main() {
  useLiveModel();

  late Directory docs;
  late List<(String, String)> sent;
  String? picked;
  setUp(() {
    docs = Directory.systemTemp.createTempSync('docs');
    sent = [];
    picked = null;
    documentsFolder = () async => docs;
    sendFile = (name, text) async => sent.add((name, text));
    pickFile = ({required maxBytes}) async => picked;
  });
  tearDown(() => docs.deleteSync(recursive: true));

  File copy() => File('${docs.path}/before-restore.json');
  List<String> names() => [for (final f in docs.listSync()) f.path.split('/').last]..sort();

  /// A backup of [count] workouts, after which the phone holds one other workout.
  Future<String> otherPhone(WidgetTester tester, {int count = 2}) => tester.core(() async {
    for (var i = 0; i < count; i++) {
      await lifted(DateTime(2026, 11, 1 + i));
    }
    final backup = await store.writeBackup(nowMs: DateTime(2026, 11, 5).millisecondsSinceEpoch);
    for (final w in await store.workouts(limit: 100)) {
      await store.deleteWorkout(id: w.id);
    }
    await lifted(DateTime(2026, 12, 20));
    return backup;
  });

  Future<int> workouts(WidgetTester tester) => tester.core(() async => (await store.workouts(limit: 100)).length);

  Future<void> choose(WidgetTester tester, String label) async {
    await tester.tapAndAnswer(find.text(label));
    // Each step of reading and writing a real file needs a turn of its own.
    for (var i = 0; i < 25; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    await tester.answer();
  }

  testWidgets('backing up and exporting hand over a file, and only a backup is noted', (tester) async {
    await tester.core(() => lifted(DateTime(2026, 12, 20)));
    await tester.show(const BackupPage());
    expect(find.text('No backup yet.'), findsOneWidget);
    await choose(tester, 'A table of all sets');
    expect(sent.single.$1, endsWith('.csv'));
    expect(sent.single.$2, contains('Dumbbell bench press'));
    expect(find.text('No backup yet.'), findsOneWidget);
    await choose(tester, 'Make a backup');
    expect(sent.last.$1, matches(r'^brawno-backup-\d{4}-\d\d-\d\d\.json$'));
    expect(sent.last.$2, contains('"format":1'));
    expect(find.textContaining('The last one was on '), findsOneWidget);
    expect(find.text('Check that it arrived.'), findsOneWidget);
  });

  testWidgets('a failed share says why and notes nothing', (tester) async {
    sendFile = (_, _) async => throw StateError('No app can take the file');
    await tester.show(const BackupPage());
    await choose(tester, 'Make a backup');
    expect(find.text('No app can take the file'), findsOneWidget);
    expect(find.text('No backup yet.'), findsOneWidget);
    expect(names(), isEmpty);
  });

  testWidgets('a backup of one day names that day once', (tester) async {
    picked = await otherPhone(tester, count: 1);
    await tester.show(const BackupPage());
    await choose(tester, 'Restore a backup');
    expect(find.textContaining('The workout is from 1 November'), findsOneWidget);
    expect(find.textContaining(' to 1 November'), findsNothing);
  });

  testWidgets('restore says what goes, keeps a copy, and can be put back', (tester) async {
    picked = await otherPhone(tester);
    await tester.show(const BackupPage());
    await choose(tester, 'Restore a backup');
    expect(find.textContaining(RegExp(r'In the file, from 5 November( 2026)?: 2 workouts\.')), findsOneWidget);
    expect(find.textContaining('On this phone now: 1 workout.'), findsOneWidget);
    expect(tester.widget<BigButton>(find.byType(BigButton).last).label, 'Keep what I have');
    await tester.tapAt(const Offset(20, 20));
    await tester.answer();
    expect(await workouts(tester), 1, reason: 'a tap outside changes nothing');
    await choose(tester, 'Restore a backup');
    await choose(tester, 'Keep what I have');
    expect(await workouts(tester), 1);
    expect(names(), isEmpty);

    await choose(tester, 'Restore a backup');
    final changes = dataChanged.value;
    await choose(tester, 'Replace everything');
    expect(find.text('Restored: 2 workouts'), findsOneWidget);
    expect(await workouts(tester), 2);
    expect(dataChanged.value, greaterThan(changes));
    expect(names(), ['before-restore.json']);

    await choose(tester, 'Undo the last restore');
    await choose(tester, 'Replace everything');
    expect(await workouts(tester), 1);
    // Only the latest copy is kept: what was there just now.
    final kept = await tester.core(() => store.lookAtBackup(json: copy().readAsStringSync()));
    expect(kept.workouts, 2);
    expect(names(), ['before-restore.json']);
  });

  testWidgets('weeks are counted like everything else', (tester) async {
    picked = await tester.core(() async {
      for (final name in ['Mine', 'Other']) {
        await store.saveWeek(
          week: Week(id: 0, name: name, days: List.filled(7, null), active: false),
          todayDate: '2026-12-29',
        );
      }
      return store.writeBackup(nowMs: DateTime(2026, 11, 5).millisecondsSinceEpoch);
    });
    await tester.show(const BackupPage());
    await choose(tester, 'Restore a backup');
    // A phone with only weeks is not empty.
    expect(find.textContaining('2 plans.'), findsWidgets);
    expect(find.textContaining('On this phone now: 2 plans.'), findsOneWidget);
  });

  testWidgets('a file that is refused changes nothing, not the earlier copy either', (tester) async {
    await tester.core(() => lifted(DateTime(2026, 12, 20)));
    copy().writeAsStringSync('the copy from before');
    for (final bad in ['not a backup', '{"format": 99}']) {
      picked = bad;
      await tester.show(const BackupPage());
      await choose(tester, 'Restore a backup');
      expect(find.byType(BottomSheet), findsNothing);
      expect(await tester.runAsync(() => restoreBackup(bad).then((_) => false, onError: (_) => true)), isTrue);
    }
    expect(await workouts(tester), 1);
    expect(copy().readAsStringSync(), 'the copy from before');
    expect(names(), ['before-restore.json']);
  });

  testWidgets('without a safety copy nothing is restored', (tester) async {
    final backup = await otherPhone(tester);
    // The folder cannot be written to: a file stands where it should be.
    final blocked = File('${docs.path}/blocked')..writeAsStringSync('');
    documentsFolder = () async => Directory(blocked.path);
    expect(await tester.runAsync(() => restoreBackup(backup).then((_) => false, onError: (_) => true)), isTrue);
    expect(await workouts(tester), 1);
  });

  testWidgets('restore is refused while a workout runs', (tester) async {
    picked = await otherPhone(tester);
    await tester.runAsync(() => live.start(null));
    await tester.show(const BackupPage());
    expect(find.text('Finish your workout first'), findsOneWidget);
    await choose(tester, 'Restore a backup');
    expect(find.byType(BottomSheet), findsNothing, reason: 'the row is pale and takes no tap');
    final refused = await tester.runAsync(() => restoreBackup(picked!).then((_) => '', onError: (Object e) => '$e'));
    expect(refused, contains('your workout'));
    expect(names(), isEmpty);
  });

  testWidgets('a new person restores from the welcome screen and lands in the app', (tester) async {
    picked = await otherPhone(tester);
    await tester.core(() async {
      for (final w in await store.workouts(limit: 10)) {
        await store.deleteWorkout(id: w.id);
      }
    });
    await tester.show(const WelcomePage());
    await choose(tester, 'I used Brawno before');
    expect(find.text('Make a backup'), findsNothing);
    await choose(tester, 'Choose a file');
    expect(find.textContaining('On this phone now'), findsNothing);
    expect(find.text('Restore this?'), findsOneWidget);
    await choose(tester, 'Restore');
    expect(await workouts(tester), 2);
    expect(settings.value.welcomed, isTrue);
    expect(find.byType(BackupPage), findsNothing);
  });

  testWidgets('the page fits 320 px at 200% and its targets are big enough', (tester) async {
    await tester.core(() => lifted(DateTime(2026, 12, 20)));
    for (final dark in [true, false]) {
      for (final welcome in [true, false]) {
        await tester.show(BackupPage(welcome: welcome), textScale: 2, dark: dark);
        tester.view.physicalSize = const Size(320, 700);
        await tester.answer();
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -900));
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
    }
    final handle = tester.ensureSemantics();
    await tester.show(const BackupPage());
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });
}
