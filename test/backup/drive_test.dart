import 'dart:async';
import 'dart:io';

import 'package:fit_app/backup/backup.dart';
import 'package:fit_app/backup/drive.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../drive_stand_in.dart';
import '../progress_data.dart';
import '../support.dart';

void main() {
  useRealStore();

  late StandInDrive drive;
  late StandInPhone phone;
  late Directory folder;
  var now = DateTime(2026, 12, 1, 18);
  var days = 0;

  setUp(() {
    drive = StandInDrive();
    folder = Directory.systemTemp.createTempSync('drive');
    documentsFolder = () async => folder;
    phone = StandInPhone(drive)..folderPath = folder.path;
    now = DateTime(2026, 12, 1, 18);
    days = 0;
  });
  tearDown(() => folder.deleteSync(recursive: true));

  /// The app as it starts: everything it knows, it reads from the phone.
  Future<DriveBackup> start([StandInPhone? on]) async {
    final backup = DriveBackup(
      on ?? phone,
      send: drive.send,
      now: () => now,
      retryAfter: Duration.zero,
      answerWithin: const Duration(milliseconds: 200),
    );
    await backup.load();
    return backup;
  }

  /// A day later, with one more workout.
  Future<void> train() async {
    now = now.add(const Duration(days: 1));
    await lifted(DateTime(2026, 11, 1).add(Duration(days: days++)));
  }

  Future<int> workoutsIn(StoredFile file) async =>
      (await store.lookAtBackup(json: String.fromCharCodes(file.bytes))).workouts;

  Future<List<int>> kept() async => [for (final f in drive.files.values) await workoutsIn(f)]..sort();

  /// Turned on, with [n] days of training backed up.
  Future<DriveBackup> backedUp(int n) async {
    await train();
    final backup = await start();
    expect(await backup.turnOn(), isTrue);
    for (var i = 1; i < n; i++) {
      await train();
      await backup.runIfDue();
    }
    return backup;
  }

  group('turning it on', () {
    test('asks Google then, and not before', () async {
      await train();
      final backup = await start();
      await backup.runIfDue();
      expect(phone.asked, 0);
      expect(drive.log, isEmpty);
      expect(await backup.turnOn(), isTrue);
      expect(phone.asked, 1);
      expect(backup.on, isTrue);
      expect(backup.lastMs, now.millisecondsSinceEpoch);
      expect(await kept(), [1]);
      expect(drive.files.values.single.properties, containsPair('checked', '1'));
      expect(drive.files.values.single.properties, containsPair('name', 'Pixel 8'));
    });

    test('a closed question leaves it off', () async {
      phone.says = false;
      final backup = await start();
      expect(await backup.turnOn(), isFalse);
      expect(backup.on, isFalse);
      expect(drive.log, isEmpty);
    });

    test('the token is written nowhere', () async {
      await backedUp(2);
      for (final file in folder.listSync().whereType<File>()) {
        expect(file.readAsStringSync(), isNot(contains('token-1')));
      }
      for (final file in drive.files.values) {
        expect(String.fromCharCodes(file.bytes), isNot(contains('token-1')));
      }
    });
  });

  group('by itself', () {
    test('once a day at most, and only when something changed', () async {
      final backup = await backedUp(1);
      final requests = drive.log.length;
      await lifted(DateTime(2026, 12, 1, 12));
      await backup.runIfDue();
      expect(drive.log.length, requests, reason: 'once today already');
      now = now.add(const Duration(days: 1));
      await backup.runIfDue();
      expect(await kept(), [1, 2]);
      final after = drive.log.length;
      now = now.add(const Duration(days: 1));
      await backup.runIfDue();
      expect(drive.log.length, after, reason: 'nothing changed');
    });

    test('the end of a workout does not wait for the next day', () async {
      final backup = await backedUp(1);
      await lifted(DateTime(2026, 12, 1, 19));
      await backup.runIfDue();
      expect(await kept(), [1]);
      await backup.runIfDue(workoutEnded: true);
      expect(await kept(), contains(2));
    });

    test('without a connection it counts as failed, and the next time goes', () async {
      final backup = await backedUp(1);
      drive.offline = true;
      await train();
      await backup.runIfDue();
      expect(backup.failingSinceMs, now.millisecondsSinceEpoch);
      drive.offline = false;
      now = now.add(const Duration(hours: 2));
      await backup.runIfDue();
      expect(await kept(), [1, 2]);
    });

    test('never while a workout runs, and never an empty app', () async {
      final backup = await start();
      expect(await backup.turnOn(), isTrue);
      expect(drive.files, isEmpty);
      await train();
      await store.startWorkout(nowMs: now.millisecondsSinceEpoch);
      await backup.runIfDue();
      expect(drive.files, isEmpty);
    });
  });

  group('the last good one stays', () {
    test('the newest three of this phone', () async {
      await backedUp(5);
      expect(await kept(), [3, 4, 5]);
    });

    test('three taps on one day push out no earlier day', () async {
      final backup = await backedUp(3);
      await train();
      await backup.backUpNow();
      for (var i = 0; i < 2; i++) {
        await lifted(DateTime(2026, 10, 1 + i));
        now = now.add(const Duration(seconds: 2));
        await backup.backUpNow();
      }
      expect(await kept(), [2, 3, 6]);
    });

    test('what arrives damaged is taken away again and nothing else', () async {
      final backup = await backedUp(3);
      drive.garble = true;
      await train();
      await backup.runIfDue();
      expect(await kept(), [1, 2, 3]);
      expect(backup.problem, isNotNull);
      expect(backup.failingSinceMs, now.millisecondsSinceEpoch);
    });

    test('a full Drive deletes nothing and says why', () async {
      final backup = await backedUp(3);
      drive.full = true;
      await train();
      await backup.runIfDue();
      expect(await kept(), [1, 2, 3]);
      expect(backup.problem, contains('Google Drive is full'));
    });

    test('closed at any request, it keeps a good one and finishes next time', () async {
      // How many requests one backup with tidying up takes.
      var backup = await backedUp(3);
      var before = drive.log.length;
      await train();
      await backup.runIfDue();
      final steps = drive.log.length - before;
      expect(steps, greaterThan(3));
      for (final afterDoing in [false, true]) {
        for (var step = 0; step < steps; step++) {
          backup = await start();
          await train();
          drive
            ..closeAt = drive.log.length + step
            ..afterDoing = afterDoing
            ..closed = Completer<void>();
          await Future.any([backup.runIfDue(), drive.closed.future]);
          final good = (await kept()).where((n) => n >= days - 1);
          expect(good, isNotEmpty, reason: 'closed at $step, $afterDoing');
          drive.closeAt = null;
          now = now.add(const Duration(days: 1));
          await (await start()).runIfDue();
          expect(await kept(), hasLength(lessThanOrEqualTo(3)), reason: 'closed at $step, $afterDoing');
          expect((await kept()).last, days, reason: 'closed at $step, $afterDoing');
        }
      }
    });

    test('two phones keep their own, and an empty new one touches nothing', () async {
      await backedUp(3);
      final second = Directory.systemTemp.createTempSync('drive2');
      addTearDown(() => second.deleteSync(recursive: true));
      final other = StandInPhone(drive, model: 'Galaxy A54')..folderPath = second.path;
      for (final w in await store.workouts(limit: 10)) {
        await store.deleteWorkout(id: w.id);
      }
      days = 0;
      final backup = await start(other);
      await backup.turnOn();
      expect(await kept(), [1, 2, 3]);
      for (var i = 0; i < 4; i++) {
        await train();
        await backup.runIfDue();
      }
      final files = (await backup.files())!;
      expect(files.where((f) => f.phone == 'Pixel 8'), hasLength(3));
      expect(files.where((f) => f.phone == 'Galaxy A54'), hasLength(3));
      expect(files.first.phone, 'Galaxy A54', reason: 'newest first');
      expect(files.first.thisPhone, isTrue);
    });
  });

  group('permission', () {
    test('taken away: says so, asks nothing by itself, and one tap allows it again', () async {
      final backup = await backedUp(1);
      phone.revoke();
      await train();
      await backup.runIfDue();
      expect(backup.needsPermission, isTrue);
      expect(phone.asked, 1, reason: 'no question out of nowhere');
      drive.token = 'token-2';
      expect(await backup.allow(), isTrue);
      expect(backup.needsPermission, isFalse);
      expect(await kept(), [1, 2]);
    });

    test('an old token is thrown away and asked for again', () async {
      final backup = await backedUp(1);
      drive.token = 'token-2';
      await train();
      await backup.runIfDue();
      expect(await kept(), [1, 2]);
      expect(backup.problem, isNull);
    });
  });

  group('turning it off', () {
    test('keeping the files leaves them', () async {
      final backup = await backedUp(2);
      await backup.turnOff(delete: false);
      expect(backup.on, isFalse);
      await train();
      await backup.runIfDue();
      expect(await kept(), [1, 2]);
    });

    test('deleting them deletes all, also after the app was closed in between', () async {
      final backup = await backedUp(3);
      drive.closeAt = drive.log.length + 2;
      final run = backup.turnOff(delete: true);
      await Future.any([run, drive.closed.future]);
      expect(drive.files, isNotEmpty);
      drive.closeAt = null;
      final again = await start();
      expect(again.on, isFalse);
      now = now.add(const Duration(hours: 2));
      await again.runIfDue();
      expect(drive.files, isEmpty);
      expect(again.lastMs, isNull);
    });

    test('without a connection they are deleted later', () async {
      final backup = await backedUp(2);
      drive.offline = true;
      await backup.turnOff(delete: true);
      expect(backup.deleting, isTrue);
      drive.offline = false;
      final requests = drive.log.length;
      now = now.add(const Duration(minutes: 10));
      await backup.runIfDue();
      expect(drive.log.length, requests, reason: 'an hour between tries');
      now = now.add(const Duration(hours: 1));
      await backup.runIfDue();
      expect(drive.files, isEmpty);
      expect(backup.deleting, isFalse);
    });
  });

  group('the account chosen for it', () {
    List<String> owners() => [for (final f in drive.files.values) f.owner];

    test('stays, whoever signs in to Brawno', () async {
      final backup = await backedUp(1);
      phone.account = 'b';
      await train();
      await (await start()).runIfDue();
      expect(owners(), ['a', 'a']);
      expect((await backup.files())!, hasLength(2));
    });

    test('still works after signing out, where Google would have to ask which', () async {
      final backup = await backedUp(1);
      phone.signedOut = true;
      await train();
      await backup.runIfDue();
      expect(owners(), ['a', 'a']);
      expect(phone.asked, 1);
    });

    test('nothing is sent or deleted when Drive answers for another', () async {
      drive.hideEmail = true;
      final backup = await backedUp(3);
      phone.account = 'b';
      final before = drive.log.length;
      await train();
      await backup.runIfDue();
      expect(drive.log.skip(before).toSet(), {'GET /drive/v3/about'});
      expect(backup.problem, contains('another account'));
      expect(backup.email, isNull);
    });

    test('another one can be chosen, and is kept on the phone', () async {
      final backup = await backedUp(2);
      expect(backup.email, 'a@example.com');
      phone.picks = 'b';
      await backup.turnOn();
      expect(owners(), ['a', 'a', 'b']);
      final again = await start();
      expect(again.email, 'b@example.com');
      expect((await again.files())!, hasLength(1));
    });

    test('bringing back with it off asks which, and leaves the backup alone', () async {
      final backup = await backedUp(2);
      await backup.turnOff(delete: false);
      final last = backup.lastMs;
      phone.picks = 'b';
      expect((await backup.files())!, isEmpty);
      expect(backup.lastMs, last);
      phone.says = false;
      expect(await backup.files(), isNull);
    });
  });

  group('a delete still waiting', () {
    /// Turned off with "delete them" while there was no connection.
    Future<DriveBackup> waiting() async {
      final backup = await backedUp(2);
      drive.offline = true;
      await backup.turnOff(delete: true);
      drive.offline = false;
      now = now.add(const Duration(hours: 2));
      return backup;
    }

    test('deletes nothing when Drive answers for another account, and is dropped with a word', () async {
      drive.hideEmail = true;
      await waiting();
      drive.files['theirs'] = StoredFile('theirs', {}, [1], owner: 'b');
      phone.account = 'b';
      await (await start()).runIfDue();
      final again = await start();
      expect(drive.files, hasLength(3));
      expect(again.deleting, isFalse);
      expect(again.notice, contains('were not deleted'));
    });

    test('is dropped with a word when another account is chosen', () async {
      final backup = await waiting();
      phone.picks = 'b';
      await backup.turnOn();
      expect([for (final f in drive.files.values) f.owner], ['a', 'a', 'b']);
      expect((await start()).notice, contains('a@example.com were not deleted'));
    });

    test('is dropped without one when the same account is turned on again', () async {
      final backup = await waiting();
      await backup.turnOn();
      expect(backup.deleting, isFalse);
      expect(backup.notice, isNull);
    });
  });

  test('no connection on the phone’s side is said as no connection', () async {
    final backup = await backedUp(1);
    phone.fails = PlatformException(code: 'offline', message: 'whatever Android says');
    await train();
    await backup.runIfDue();
    expect(backup.problem, 'No connection to Google. Brawno tries again.');
    expect(File('android/app/src/online/kotlin/app/brawno/DrivePart.kt').readAsStringSync(), contains('NETWORK_ERROR'));
  });

  test('only closing Google’s question is silent', () {
    final part = File('android/app/src/online/kotlin/app/brawno/DrivePart.kt').readAsStringSync();
    expect(part, contains('CommonStatusCodes.CANCELED'));
  });

  group('when Google stumbles', () {
    test('a file already gone counts as deleted', () async {
      final backup = await backedUp(2);
      drive.goneOnDelete = true;
      await backup.turnOff(delete: true);
      expect(backup.deleting, isFalse);
      expect(drive.files, isEmpty);
    });

    for (final (status, reason) in [(503, 'backendError'), (429, 'x'), (403, 'userRateLimitExceeded')]) {
      test('$status is tried twice more, then said in our words', () async {
        final backup = await backedUp(1);
        drive
          ..busyWith = (status, reason)
          ..busy = 2;
        await train();
        await backup.runIfDue();
        expect(await kept(), [1, 2]);
        drive.busy = 3;
        await train();
        await backup.runIfDue();
        expect(backup.problem, 'Google Drive is busy. Brawno tries again.');
      });
    }

    test('Google’s services that never answer hold nothing up', () async {
      final backup = await backedUp(1);
      phone.silent = true;
      await train();
      await backup.runIfDue();
      expect(backup.problem, 'Google did not answer. Brawno tries again.');
      phone.silent = false;
      await backup.backUpNow();
      expect(await kept(), [1, 2]);
    });
  });

  test('turned off while a backup is on its way, it stays off and nothing breaks', () async {
    final backup = await backedUp(1);
    for (var i = 0; i < 20; i++) {
      await train();
      await backup.turnOn();
      // Turning off saves at once, beside whatever else is saving.
      await Future.wait([backup.backUpNow(), backup.turnOff(delete: false), backup.turnOff(delete: false)]);
      expect(backup.on, isFalse);
      expect((await start()).on, isFalse);
    }
  });

  group('bringing back', () {
    test('what was downloaded is the file that was sent', () async {
      final backup = await backedUp(2);
      final newest = (await backup.files())!.first;
      expect(newest.workouts, 2);
      final json = await backup.download(newest);
      expect((await store.lookAtBackup(json: json)).workouts, 2);
    });

    test('a cut-off download is refused and changes nothing', () async {
      final backup = await backedUp(2);
      final newest = (await backup.files())!.first;
      final file = drive.files.values.last;
      final whole = file.bytes;
      // The size Drive said before no longer holds.
      file.bytes = whole.sublist(0, whole.length - 10);
      await expectLater(backup.download(newest), throwsA(isA<StateError>()));
      expect((await store.workouts(limit: 10)), hasLength(2));
    });
  });

  group('failing', () {
    test('counts from the first failure and ends with the next success', () async {
      final backup = await backedUp(1);
      drive.offline = true;
      await train();
      await backup.runIfDue();
      final first = now.millisecondsSinceEpoch;
      await train();
      await (await start()).runIfDue();
      final again = await start();
      expect(again.failingSinceMs, first);
      expect(again.problem, contains('No connection'));
      drive.offline = false;
      await train();
      await again.runIfDue();
      expect(again.failingSinceMs, isNull);
      expect(again.problem, isNull);
    });
  });

  test('a new restore point is made after bringing one back', () async {
    final backup = await backedUp(2);
    await restoreBackup(await backup.download((await backup.files())!.last));
    now = now.add(const Duration(days: 1));
    await backup.runIfDue();
    expect(await kept(), [1, 1, 2], reason: 'each day keeps its own');
  });
}
