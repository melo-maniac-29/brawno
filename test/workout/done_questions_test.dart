// What the app asks by itself in the first two weeks: three things, one at a time, in one order.
import 'dart:io';

import 'package:fit_app/backup/backup.dart';
import 'package:fit_app/backup/backup_ask.dart';
import 'package:fit_app/backup/drive.dart';
import 'package:fit_app/workout/questions.dart';
import 'package:fit_app/you/training_alert.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../drive_stand_in.dart';
import '../support.dart';
import '../week_support.dart';
import '../you_data.dart' show YouTester;

void main() {
  useThursday();

  late Directory docs;
  late StandInPhone phone;
  setUp(() {
    docs = Directory.systemTemp.createTempSync('docs');
    documentsFolder = () async => docs;
    setTrainingAlerts = (alerts) async {};
  });
  tearDown(() {
    driveBackup = null;
    docs.deleteSync(recursive: true);
  });

  /// A phone that can back up to Drive, with the backup off.
  Future<DriveBackup> withDrive(WidgetTester tester) => tester.core(() async {
    final drive = StandInDrive();
    phone = StandInPhone(drive)..folderPath = docs.path;
    final backup = DriveBackup(phone, send: drive.send);
    await backup.load();
    return driveBackup = backup;
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.answer();
  }

  /// Both questions where the Done page has them.
  Widget page(int workout) => Scaffold(
    body: SingleChildScrollView(
      child: Column(children: [OwnPlanNote(workout), BackupAsk(workout), TrainingAsk(workout)]),
    ),
  );

  test('the order: the rest alert, the backup, the training days, then nothing, and never two at once', () {
    expect(Ask.values, [Ask.restAlert, Ask.backup, Ask.trainingDays]);
    expect([for (var n = 1; n <= 6; n++) askOnDone(n)], [null, Ask.backup, Ask.trainingDays, null, null, null]);
    // The rest alert is asked at the first rest, which is no Done page.
    expect([for (var n = 0; n < 50; n++) askOnDone(n)], isNot(contains(Ask.restAlert)));
  });

  testWidgets('the Done page of the second workout offers the Drive backup, and only that', (tester) async {
    final week = await tester.usualWeek();
    final drive = await withDrive(tester);
    final first = await tester.done(week.push, 0);
    await tester.show(page(first));
    await tester.answer();
    expect(find.textContaining('?'), findsNothing);

    final second = await tester.done(week.pull, 1);
    await tester.pumpWidget(const SizedBox());
    await tester.show(page(second));
    await tester.answer();
    expect(find.text('Keep your workouts safe?'), findsOneWidget);
    expect(find.text('They go to your own Google Drive.'), findsOneWidget);
    expect(find.textContaining('training days?'), findsNothing);
    expect(phone.asked, 0, reason: 'Google is asked only after a yes');
    await tester.tap(find.text('Yes'));
    await settle(tester);
    expect(drive.on, isTrue);
    expect(find.text('Keep your workouts safe?'), findsNothing);

    final third = await tester.done(week.legs, 3);
    await tester.pumpWidget(const SizedBox());
    await tester.show(page(third));
    await tester.answer();
    expect(find.text('Keep your workouts safe?'), findsNothing);
    expect(find.textContaining('training days?'), findsOneWidget);
  });

  testWidgets('"Not now" takes it away, and it does not come back on the third', (tester) async {
    final week = await tester.usualWeek();
    final drive = await withDrive(tester);
    await tester.done(week.push, 0);
    final second = await tester.done(week.pull, 1);
    await tester.show(page(second));
    await tester.answer();
    await tester.tap(find.text('Not now'));
    await tester.pump();
    expect(find.text('Keep your workouts safe?'), findsNothing);
    expect((drive.on, phone.asked), (false, 0));
    final third = await tester.done(week.legs, 3);
    await tester.pumpWidget(const SizedBox());
    await tester.show(page(third));
    await tester.answer();
    expect(find.text('Keep your workouts safe?'), findsNothing);
  });

  testWidgets('not where there is no Drive backup, nor where it is on already', (tester) async {
    final week = await tester.usualWeek();
    await tester.done(week.push, 0);
    final second = await tester.done(week.pull, 1);
    await tester.show(page(second));
    await tester.answer();
    expect(find.text('Keep your workouts safe?'), findsNothing);
    final drive = await withDrive(tester);
    await tester.core(drive.turnOn);
    await tester.pumpWidget(const SizedBox());
    await tester.show(page(second));
    await tester.answer();
    expect(find.text('Keep your workouts safe?'), findsNothing);
  });

  testWidgets('someone with a plan of their own is told once what stays, on the first Done page', (tester) async {
    final own = await tester.workoutOf('Mine', 'barbell-squat');
    final first = await tester.done(own, 0);
    await tester.show(page(first), textScale: 2);
    await tester.answer();
    expect(find.text(ownPlanWords), findsOneWidget);
    expect(tester.takeException(), isNull);
    final second = await tester.done(own, 1);
    await tester.pumpWidget(const SizedBox());
    await tester.show(page(second));
    await tester.answer();
    expect(find.text(ownPlanWords), findsNothing);
  });

  testWidgets('someone who took a plan is not told', (tester) async {
    final week = await tester.usualWeek();
    final first = await tester.done(week.push, 0);
    await tester.show(page(first));
    await tester.answer();
    expect(find.text(ownPlanWords), findsNothing);
  });

  testWidgets('it fits a narrow phone with large text', (tester) async {
    final week = await tester.usualWeek();
    await withDrive(tester);
    await tester.done(week.push, 0);
    final second = await tester.done(week.pull, 1);
    tester.view.physicalSize = const Size(320, 568);
    await tester.show(page(second), textScale: 2);
    await tester.answer();
    expect(find.text('Not now'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
