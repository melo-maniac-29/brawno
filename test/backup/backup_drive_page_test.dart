/// The backup page on a phone that can back up to Google Drive.
library;

import 'dart:io';

import 'package:fit_app/backup/backup.dart';
import 'package:fit_app/backup/backup_page.dart';
import 'package:fit_app/backup/drive.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../drive_stand_in.dart';
import '../live_support.dart';
import '../progress_data.dart';
import '../support.dart';
import '../you_data.dart';

void main() {
  useLiveModel();

  late Directory docs;
  late StandInDrive drive;
  late StandInPhone phone;
  var ago = Duration.zero;
  setUp(() {
    docs = Directory.systemTemp.createTempSync('docs');
    documentsFolder = () async => docs;
    drive = StandInDrive();
    phone = StandInPhone(drive)..folderPath = docs.path;
    ago = Duration.zero;
  });
  tearDown(() {
    driveBackup = null;
    docs.deleteSync(recursive: true);
  });

  /// Lets the taps, the files and the requests finish.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.answer();
  }

  Future<void> choose(WidgetTester tester, String label) async {
    await tester.tapAndAnswer(find.text(label).last);
    await settle(tester);
  }

  /// The app with Drive, its clock [ago] behind, and one workout.
  Future<DriveBackup> withDrive(WidgetTester tester, {bool on = false}) async => (await tester.core(() async {
    await lifted(DateTime(2026, 12, 20));
    final backup = DriveBackup(phone, send: drive.send, now: () => DateTime.now().subtract(ago));
    await backup.load();
    if (on) await backup.turnOn();
    return driveBackup = backup;
  }));

  testWidgets('without Drive there is no switch and nothing about Google', (tester) async {
    await tester.show(const BackupPage());
    expect(find.textContaining('Google'), findsNothing);
    expect(find.text('Make a backup'), findsOneWidget);
  });

  testWidgets('the switch asks Google, backs up and says when', (tester) async {
    await withDrive(tester);
    await tester.show(const BackupPage());
    expect(find.text('No backup yet.'), findsOneWidget);
    expect(phone.asked, 0, reason: 'opening the page asks nothing');
    await choose(tester, 'Google Drive');
    expect(phone.asked, 1);
    expect(find.textContaining('Backed up today at '), findsOneWidget);
    expect(find.text('In your own Google Drive, in a place only Brawno can open. We never see it.'), findsOneWidget);
    expect(find.text('Back up now'), findsOneWidget);
    expect(find.text('Without Google'), findsOneWidget);
    expect(find.text('Save a file'), findsOneWidget);
    expect(drive.files, hasLength(1));
  });

  testWidgets('a closed question leaves the switch off', (tester) async {
    phone.says = false;
    await withDrive(tester);
    await tester.show(const BackupPage());
    await choose(tester, 'Google Drive');
    expect(find.text('No backup yet.'), findsOneWidget);
    expect(find.text('Make a backup'), findsOneWidget);
  });

  testWidgets('three days without success are said at the top, with the reason', (tester) async {
    ago = const Duration(days: 4);
    final backup = await withDrive(tester, on: true);
    drive.full = true;
    ago = const Duration(days: 3, hours: 1);
    await tester.runAsync(backup.backUpNow);
    ago = Duration.zero;
    await tester.show(const BackupPage());
    await settle(tester);
    expect(find.textContaining('Not backed up since '), findsOneWidget);
    expect(find.textContaining('Google Drive is full'), findsOneWidget);
  });

  testWidgets('permission taken away is said, with one button that asks again', (tester) async {
    await withDrive(tester, on: true);
    phone.revoke();
    await tester.show(const BackupPage());
    await settle(tester);
    expect(find.text('Brawno may no longer use your Google Drive.'), findsOneWidget);
    expect(phone.asked, 1);
    drive.token = 'token-2';
    await choose(tester, 'Allow again');
    expect(find.text('Brawno may no longer use your Google Drive.'), findsNothing);
  });

  testWidgets('turning it off asks about the files: back keeps it on, delete deletes', (tester) async {
    await withDrive(tester, on: true);
    await tester.show(const BackupPage());
    await choose(tester, 'Google Drive');
    expect(find.text('Turn off the Drive backup?'), findsOneWidget);
    await tester.tapAt(const Offset(20, 20));
    await settle(tester);
    expect(driveBackup!.on, isTrue);
    await choose(tester, 'Google Drive');
    await choose(tester, 'Turn off and keep them');
    expect((driveBackup!.on, drive.files.length), (false, 1));
    expect(find.textContaining('The last one was on '), findsOneWidget);
    await choose(tester, 'Google Drive');
    await choose(tester, 'Google Drive');
    await choose(tester, 'Turn off and delete them');
    expect(drive.files, isEmpty);
  });

  testWidgets('the warning before deleting speaks of all phones, and names the others known', (tester) async {
    await withDrive(tester, on: true);
    await tester.show(const BackupPage());
    await choose(tester, 'Google Drive');
    expect(find.text('This deletes the backups of all your phones'), findsOneWidget);
    await tester.tapAt(const Offset(20, 20));
    await settle(tester);
    drive.files['other'] = StoredFile('other', {'phone': 'x', 'name': 'Galaxy A54', 'made': '1'}, [1]);
    // Opened anew, so that it looks at Drive again.
    await tester.pumpWidget(const SizedBox());
    await tester.show(const BackupPage());
    await settle(tester);
    await choose(tester, 'Google Drive');
    expect(find.text('This deletes the backups of all your phones, Galaxy A54 too'), findsOneWidget);
  });

  testWidgets('bringing back from Drive says which phone, asks, and keeps a copy', (tester) async {
    await withDrive(tester, on: true);
    await tester.core(() => lifted(DateTime(2026, 12, 21)));
    await tester.show(const BackupPage());
    await choose(tester, 'Restore from Google Drive');
    expect(find.textContaining('Pixel 8, today at '), findsOneWidget);
    await tester.tapAndAnswer(find.textContaining('Pixel 8, today at '));
    await settle(tester);
    expect(find.textContaining('On this phone now: 2 workouts.'), findsOneWidget);
    await choose(tester, 'Replace everything');
    expect(await tester.core(() async => (await store.workouts(limit: 10)).length), 1);
    expect(File('${docs.path}/before-restore.json').existsSync(), isTrue);
  });

  testWidgets('the account is shown, and another can be chosen', (tester) async {
    await withDrive(tester, on: true);
    await tester.show(const BackupPage());
    expect(find.text('a@example.com'), findsOneWidget);
    phone.picks = 'b';
    await choose(tester, 'Google account');
    expect(find.text('b@example.com'), findsOneWidget);
  });

  testWidgets('without an address the page says it cannot show the account', (tester) async {
    drive.hideEmail = true;
    await withDrive(tester, on: true);
    await tester.show(const BackupPage());
    expect(find.text('Which account cannot be shown'), findsOneWidget);
  });

  testWidgets('turned off with the files kept, nothing says they are only on this phone', (tester) async {
    final backup = await withDrive(tester, on: true);
    await tester.runAsync(() => backup.turnOff(delete: false));
    await tester.show(const BackupPage());
    await settle(tester);
    expect(find.textContaining('only on this phone'), findsNothing);
    expect(find.textContaining('Your backups stay in your Google Drive'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.show(const Scaffold(body: BackupRows()));
    await settle(tester);
    expect(find.textContaining('only on this phone'), findsNothing);
    expect(find.text('Off. Your backups stay in your Google Drive.'), findsOneWidget);
    expect(find.text('Turn on'), findsOneWidget);
  });

  testWidgets('an app with nothing in it says so when asked to back up', (tester) async {
    await tester.core(() async {
      final backup = DriveBackup(phone, send: drive.send);
      await backup.load();
      await backup.turnOn();
      driveBackup = backup;
    });
    await tester.show(const BackupPage());
    await choose(tester, 'Back up now');
    expect(find.text('There is nothing to back up yet.'), findsOneWidget);
    expect(drive.files, isEmpty);
  });

  testWidgets('files that cannot be deleted without the permission are said', (tester) async {
    final backup = await withDrive(tester, on: true);
    phone.revoke();
    await tester.runAsync(() => backup.turnOff(delete: true));
    await tester.show(const BackupPage());
    await settle(tester);
    expect(find.textContaining('Delete them in Google Drive: Settings, Manage apps.'), findsOneWidget);
  });

  testWidgets('a new phone brings back from Drive on the first page', (tester) async {
    await withDrive(tester, on: true);
    await tester.show(const BackupPage(welcome: true));
    expect(find.text('Google Drive'), findsNothing, reason: 'no switch before there is anything');
    await choose(tester, 'Restore from Google Drive');
    expect(find.textContaining('Pixel 8, today at '), findsOneWidget);
  });

  testWidgets('the page with Drive fits 320 px at 200% and its targets are big enough', (tester) async {
    await withDrive(tester, on: true);
    for (final dark in [true, false]) {
      await tester.show(const BackupPage(), textScale: 2, dark: dark);
      tester.view.physicalSize = const Size(320, 700);
      await tester.answer();
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -900));
      await tester.pump();
      expect(tester.takeException(), isNull);
    }
    final handle = tester.ensureSemantics();
    await tester.show(const BackupPage());
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });
}
