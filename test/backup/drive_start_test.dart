/// When the Drive backup is there at all, and what sets it off.
library;

import 'dart:io';
import 'dart:ui';

import 'package:fit_app/online/online.dart';
import 'package:fit_app/backup/backup.dart';
import 'package:fit_app/backup/drive.dart';
import 'package:fit_app/backup/drive_start.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:flutter_test/flutter_test.dart';

import '../drive_stand_in.dart';
import '../live_support.dart';
import '../progress_data.dart';

class _NoGoogle extends StandInPhone {
  _NoGoogle(super.drive);
  @override
  Future<bool> available() async => false;
}

void main() {
  useLiveModel();

  late Directory folder;
  late StandInDrive drive;
  setUp(() {
    folder = Directory.systemTemp.createTempSync('drive');
    documentsFolder = () async => folder;
    drive = StandInDrive();
  });
  tearDown(() {
    online = null;
    driveBackup = null;
    folder.deleteSync(recursive: true);
  });

  Online built() => configuredOnline(url: 'https://example.com', clientId: 'x', debug: false)!;

  testWidgets('not without the online part, nor without Google’s services', (tester) async {
    final phone = StandInPhone(drive)..folderPath = folder.path;
    await tester.runAsync(() => startDriveBackup(phone: phone, send: drive.send));
    expect(driveBackup, isNull);
    online = built();
    final none = _NoGoogle(drive)..folderPath = folder.path;
    await tester.runAsync(() => startDriveBackup(phone: none, send: drive.send));
    expect(driveBackup, isNull);
    await tester.runAsync(() => startDriveBackup(phone: phone, send: drive.send));
    expect(driveBackup, isNotNull);
  });

  /// Real time for the files and requests of a backup.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  testWidgets('a finished workout and leaving the app set it off, a running one does not', (tester) async {
    online = built();
    final phone = StandInPhone(drive)..folderPath = folder.path;
    var day = DateTime(2026, 12, 1);
    final stop = await tester.runAsync(() async {
      final stop = await startDriveBackup(phone: phone, send: drive.send, now: () => day);
      await lifted(DateTime(2026, 11, 19));
      await driveBackup!.turnOn();
      await lifted(DateTime(2026, 11, 20));
      return stop;
    });
    addTearDown(stop!);

    int sent() => drive.log.where((line) => line.startsWith('POST')).length;

    Future<void> leave() async {
      for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await settle(tester);
      for (final state in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
    }

    await tester.runAsync(() => live.start(null));
    await leave();
    expect(sent(), 1, reason: 'not while training');
    await tester.runAsync(() => live.discard());
    await settle(tester);
    expect(sent(), 2, reason: 'when the workout ends, on the same day too');
    await tester.runAsync(() => lifted(DateTime(2026, 11, 21)));
    await leave();
    expect(sent(), 2, reason: 'other changes wait a day');
    day = DateTime(2026, 12, 2);
    await leave();
    expect(sent(), 3, reason: 'when the app is left');
  });
}
