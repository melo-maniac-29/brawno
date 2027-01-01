/// What only Android reads, held to what the app does.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Clips so that the database fits, and coach/ because clients' training is not the trainer's to
/// copy. The database and its log stay in: nothing else is left out, and nothing is picked.
void _leavesOut(String rules, String way) {
  for (final folder in ['clips/', 'coach/']) {
    expect(rules, contains('<exclude domain="file" path="$folder"'), reason: way);
  }
  expect('<exclude'.allMatches(rules), hasLength(2), reason: way);
  expect(rules, isNot(contains('<include')), reason: way);
}

void main() {
  final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();

  test('3D clips and a trainer’s copy of clients are in neither backup nor transfer', () {
    expect(manifest, contains('android:dataExtractionRules="@xml/backup_rules"'));
    final rules = File('android/app/src/main/res/xml/backup_rules.xml').readAsStringSync();
    // Where lib/app.dart keeps them: a folder of the app's files.
    expect(File('lib/app.dart').readAsStringSync(), contains("Directory('\$folder/clips')"));
    for (final way in ['cloud-backup', 'device-transfer']) {
      final part = RegExp('<$way>(.*?)</$way>', dotAll: true).firstMatch(rules)![1]!;
      _leavesOut(part, way);
    }
    // Android 11 and older.
    expect(manifest, contains('android:fullBackupContent="@xml/backup_rules_old"'));
    _leavesOut(File('android/app/src/main/res/xml/backup_rules_old.xml').readAsStringSync(), 'old');
  });

  test('the buttons of the rest clock have the receiver that hears them', () {
    expect(manifest, contains('com.dexterous.flutterlocalnotifications.ActionBroadcastReceiver'));
    final alert = File('lib/workout/rest_alert.dart').readAsStringSync();
    // Android starts it by name when the app is closed: without the mark a release build drops it.
    expect(alert, contains("@pragma('vm:entry-point')\nFuture<void> restActionPressed("));
  });

  test('a shared link opens through the activity that has no screen, as files do', () {
    final alias = RegExp(r'<activity-alias(.*?)</activity-alias>', dotAll: true).firstMatch(manifest)!;
    expect(alias[1], contains('android:targetActivity=".ReceiveActivity"'));
    expect(alias[1], contains('android:scheme="brawno"'));
    expect(alias[1], contains(r'android:enabled="${brawnoLinks}"'));
    // Android wants the target declared before its alias.
    expect(alias.start, greaterThan(manifest.indexOf('android:name=".ReceiveActivity"')));
    final receive = File('android/app/src/main/kotlin/app/brawno/ReceiveActivity.kt').readAsStringSync();
    expect(receive, contains('"brawno"'));
  });

  test('plan, team, trainer and profile links go the same way into the running app, never a second copy of it', () {
    final alias = RegExp(r'<activity-alias(.*?)</activity-alias>', dotAll: true).firstMatch(manifest)![1]!;
    for (final host in ['plan', 'join', 'coach', 'u', 'w']) {
      expect(alias, contains('<data android:scheme="brawno" android:host="$host"/>'), reason: host);
    }
    // No other door: a second component taking these links could start the app inside the sender.
    expect('android:scheme="brawno"'.allMatches(manifest), hasLength(5));
    // Of the website, a profile's and a planned workout's address alone, and only where the website says the app may.
    expect('android:scheme="https"'.allMatches(manifest), hasLength(2));
    expect(alias, contains('<intent-filter android:autoVerify="true">'));
    for (final path in ['/u/', '/w/']) {
      expect(
        alias,
        contains('<data android:scheme="https" android:host="brawno.pages.dev" android:pathPrefix="$path"/>'),
      );
    }
    expect(manifest, contains('android:launchMode="singleTop"'));
    final receive = File('android/app/src/main/kotlin/app/brawno/ReceiveActivity.kt').readAsStringSync();
    expect(receive, contains('startActivity(toApp(Intent.ACTION_VIEW, link))'));
    // One intent for the app, in its own task and to the screen already there.
    expect('MainActivity::class.java'.allMatches(receive), hasLength(1));
    for (final flag in ['NEW_TASK', 'CLEAR_TOP', 'SINGLE_TOP']) {
      expect(receive, contains('Intent.FLAG_ACTIVITY_$flag'), reason: flag);
    }
    final part = File('android/app/src/online/kotlin/app/brawno/OnlinePart.kt').readAsStringSync();
    expect(part, contains('"plan" ->'));
    expect(part, contains('"join" ->'));
    expect(part, contains('"coach" ->'));
    expect(part, contains('"w" ->'));
    expect(part, contains('"u" ->'));
    // Without a name there is no link: not "u/null".
    expect(part, contains(r'"u" -> data.lastPathSegment?.let { "u/$it" } ?: return'));
    for (final side in [part, receive]) {
      expect(side, contains('"brawno.pages.dev"'));
    }
  });

  test('a picture goes out with a fixed title, and a photo is read small and without its details', () {
    final files = File('android/app/src/main/kotlin/app/brawno/Files.kt').readAsStringSync();
    expect(files, contains('"A picture from Brawno"'));
    expect(files, isNot(contains('says')));
    expect(files, contains('ImageDecoder.decodeBitmap'));
    expect(files, contains('ALLOCATOR_SOFTWARE'));
    expect(files, contains('setTargetSize'));
    expect(files, contains('compress(Bitmap.CompressFormat.JPEG'));
    expect(files, contains('"That picture could not be opened"'));
  });

  test('Drive is asked for the app’s own folder only, in a build with the online part only', () {
    final part = File('android/app/src/online/kotlin/app/brawno/DrivePart.kt').readAsStringSync();
    expect(RegExp(r'googleapis\.com/auth/[a-z.]+').allMatches(part).map((m) => m[0]), [
      'googleapis.com/auth/drive.appdata',
    ]);
    // The token is handed to Dart and kept nowhere.
    for (final keeps in ['Log.', 'println', 'SharedPreferences', 'FileOutputStream', 'writeText']) {
      expect(part, isNot(contains(keeps)), reason: keeps);
    }
    // A phone's id for Drive must not travel to another phone.
    expect(part, contains('noBackupFilesDir'));
    // It backs up on any connection, so nothing asks which one there is.
    expect(manifest, isNot(contains('ACCESS_NETWORK_STATE')));
    expect(File('android/app/src/online/AndroidManifest.xml').existsSync(), isFalse);
    expect(part, isNot(contains('ConnectivityManager')));
  });

  test('the release is refused without the fingerprint of its key', () async {
    final workflow = File('.github/workflows/release.yml').readAsStringSync();
    final step = workflow.substring(workflow.indexOf('- name: Check the signature'));
    final script = step
        .substring(step.indexOf('run: |\n') + 7, step.indexOf('      - uses:'))
        .split('\n')
        .map((line) => line.trimLeft())
        .join('\n');
    final folder = await Directory.systemTemp.createTemp('release');
    addTearDown(() => folder.delete(recursive: true));
    File('${folder.path}/build/app/outputs/flutter-apk/app-release.apk').createSync(recursive: true);
    File('${folder.path}/tool/check_release_apk.sh')
      ..createSync(recursive: true)
      ..writeAsStringSync('#!/bin/sh\n');
    await Process.run('chmod', ['+x', '${folder.path}/tool/check_release_apk.sh']);
    Future<int> run(String fingerprint) async => (await Process.run(
      'bash',
      ['-euo', 'pipefail', '-c', script],
      workingDirectory: folder.path,
      environment: {'CERT_SHA256': fingerprint, 'APK': 'x.apk'},
    )).exitCode;
    expect(await run(''), isNot(0));
    expect(await run('ab:cd'), 0);
  });

  test('the release is refused without a setting of the online part', () async {
    final step = File('.github/workflows/release.yml').readAsStringSync().split('- name: The online part').last;
    final script = step.substring(step.indexOf('run: |\n') + 7, step.indexOf('      - name:'));
    final names = RegExp(r'^ +(BRAWNO_\w+): ', multiLine: true).allMatches(step.split('run: |').first);
    final all = {for (final name in names) name[1]!: 'x'};
    expect(all, hasLength(6));
    final folder = await Directory.systemTemp.createTemp('online');
    addTearDown(() => folder.delete(recursive: true));
    Future<int> run(Map<String, String> given) async => (await Process.run(
      'bash',
      ['-euo', 'pipefail', '-c', script],
      environment: {...given, 'RUNNER_TEMP': folder.path},
    )).exitCode;
    for (final name in all.keys) {
      expect(await run({...all, name: ''}), isNot(0), reason: name);
    }
    expect(await run(all), 0);
    expect(jsonDecode(File('${folder.path}/online.json').readAsStringSync()), all);
  });
}
