/// Sets up the Drive backup where there can be one.
library;

import 'dart:async';

import 'package:fit_app/online/online.dart';
import 'package:fit_app/progress/drive.dart';
import 'package:fit_app/progress/drive_api.dart';
import 'package:fit_app/progress/drive_phone.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:flutter/widgets.dart';

/// Sets [driveBackup] if the app is built with the online part and the phone has Google's services,
/// and from then on backs up when a workout ends and when the app is left. Nothing wakes the phone
/// for it. Gives what stops it again, or null where there is no such backup.
Future<VoidCallback?> startDriveBackup({DrivePhone? phone, DriveSend send = httpSend, DateTime Function()? now}) async {
  if (online == null) return null;
  final on = phone ?? AndroidDrivePhone();
  final DriveBackup backup;
  try {
    if (!await on.available().timeout(const Duration(seconds: 30))) return null;
    backup = DriveBackup(on, send: send, now: now);
    await backup.load();
  } on Object {
    // Then there is no switch, and everything else works.
    return null;
  }
  driveBackup = backup;
  // Nobody waits for it: training goes on whatever becomes of it.
  void run({bool workoutEnded = false}) =>
      unawaited(backup.runIfDue(workoutEnded: workoutEnded).catchError((Object _) {}));
  var training = live.workout != null;
  void watch() {
    final still = live.workout != null;
    if (training && !still) run(workoutEnded: true);
    training = still;
  }

  live.addListener(watch);
  final left = AppLifecycleListener(onHide: run);
  return () {
    live.removeListener(watch);
    left.dispose();
  };
}
