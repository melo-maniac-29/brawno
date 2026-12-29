/// What only Android reads, held to what the app does.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();

  test('3D clips are in neither backup nor transfer, so that the database fits', () {
    expect(manifest, contains('android:dataExtractionRules="@xml/backup_rules"'));
    final rules = File('android/app/src/main/res/xml/backup_rules.xml').readAsStringSync();
    // Where lib/app.dart keeps them: a folder of the app's files.
    expect(File('lib/app.dart').readAsStringSync(), contains("Directory('\$folder/clips')"));
    for (final way in ['cloud-backup', 'device-transfer']) {
      final part = RegExp('<$way>(.*?)</$way>', dotAll: true).firstMatch(rules)![1]!;
      expect(part, contains('<exclude domain="file" path="clips/"'), reason: way);
      // The database and its log stay in: nothing else is left out, and nothing is picked.
      expect('<exclude'.allMatches(part), hasLength(1), reason: way);
      expect(part, isNot(contains('<include')), reason: way);
    }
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
}
