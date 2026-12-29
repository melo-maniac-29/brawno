/// Making, sharing and restoring backups. The core checks and replaces; this keeps the
/// copy from before, so a restore can be taken back.
library;

import 'dart:io';

import 'package:fit_app/app.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/files.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:path_provider/path_provider.dart';

/// The same limit the core has.
const maxBackupBytes = 64 * 1024 * 1024;

/// The phone's side of this. Tests set their own.
Future<Directory> Function() documentsFolder = getApplicationDocumentsDirectory;
Future<void> Function(String name, String text) sendFile = shareFile;
Future<String?> Function({required int maxBytes}) pickFile = openFile;

Future<File> _file(String name) async => File('${(await documentsFolder()).path}/$name');

int _now() => DateTime.now().millisecondsSinceEpoch;

String _date() => DateTime.now().toIso8601String().substring(0, 10);

/// When a backup was last handed to Android to share. That does not prove it was saved.
Future<int?> lastShared() async {
  final file = await _file('last-backup');
  return await file.exists() ? int.tryParse(await file.readAsString()) : null;
}

Future<void> shareBackup() async {
  final now = _now();
  await sendFile('brawno-backup-${_date()}.json', await store.writeBackup(nowMs: now));
  await (await _file('last-backup')).writeAsString('$now', flush: true);
}

Future<void> shareCsv() async => sendFile('brawno-workouts-${_date()}.csv', await store.writeCsv());

/// What the phone holds now, as a restore's warning says it.
Future<BackupSummary> presentData() async => store.lookAtBackup(json: await store.writeBackup(nowMs: _now()));

const _safety = 'before-restore.json';

/// The data from before the last restore, or null.
Future<String?> safetyCopy() async {
  // The second name is only there if the app was closed half way through writing a new copy.
  for (final name in [_safety, '$_safety.old']) {
    final file = await _file(name);
    if (await file.exists()) return file.readAsString();
  }
  return null;
}

/// Replaces everything with [json], after saving what is here. On any failure nothing has
/// changed, neither the data nor the copy from before the last restore.
Future<void> restoreBackup(String json) async {
  if (await store.activeWorkout() != null) throw StateError('Finish or discard the running workout first.');
  // A file that will be refused must not reach the copy.
  await store.lookAtBackup(json: json);
  final copy = await _file(_safety);
  final temp = await _file('$_safety.tmp');
  final old = await _file('$_safety.old');
  await temp.writeAsString(await store.writeBackup(nowMs: _now()), flush: true);
  final had = await copy.exists();
  if (had) await copy.rename(old.path);
  try {
    await temp.rename(copy.path);
    await store.restoreBackup(json: json);
  } on Object {
    if (had) {
      await old.rename(copy.path);
    } else if (await copy.exists()) {
      await copy.delete();
    }
    rethrow;
  }
  try {
    if (await old.exists()) await old.delete();
  } on FileSystemException {
    // Restored; a spare file is left behind.
  }
}

/// Reads everything again after a restore.
Future<void> reloadApp() async {
  await reloadSettings();
  // Restored data is not a first time in the app.
  if (!settings.value.welcomed) await changeSettings(settings.value.change(welcomed: true));
  await live.load();
  dataChanged.value++;
}
