import 'package:fit_app/app.dart';
import 'package:fit_app/you/settings_page.dart';
import 'package:fit_app/you/training_alert.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../live_support.dart';
import '../support.dart';
import '../week_support.dart';
import '../you_data.dart' show YouTester;

void main() {
  useThursday();

  final set = <List<TrainingAlert>>[];
  setUp(() {
    set.clear();
    setTrainingAlerts = (alerts) async => set.add(alerts);
  });

  testWidgets('off until said yes, then the next two planned days at the usual time, and no more', (tester) async {
    final week = await tester.usualWeek();
    await tester.done(week.push, 0);
    await tester.done(week.pull, 1);
    on(3, 7);
    expect(await tester.core(trainingAlertsDue), isEmpty);

    await tester.core(() => setTrainingAlert(true));
    // Thursday and Friday, at ten, when the workouts began.
    expect(
      [for (final a in set.last) DateTime.fromMillisecondsSinceEpoch(a.at)],
      [DateTime(2026, 12, 31, 10), DateTime(2027, 1, 1, 10)],
    );
    expect(set.last.first.title, startsWith('Legs today. About '));

    // A day already done is not told of, and a time that has passed neither.
    await tester.done(week.legs, 3);
    expect(
      DateTime.fromMillisecondsSinceEpoch((await tester.core(trainingAlertsDue)).first.at),
      DateTime(2027, 1, 1, 10),
    );

    await tester.core(() => setTrainingAlert(false));
    expect(set.last, isEmpty);
    expect(settings.value.trainingAlert, isFalse);
  });

  testWidgets('without a plan or a workout there is nothing to tell', (tester) async {
    await tester.core(() => setTrainingAlert(true));
    expect(set.last, isEmpty);
    await tester.usualWeek();
    expect(await tester.core(trainingAlertsDue), isEmpty);
  });

  testWidgets('asked after the third workout and not again, and a no of the phone is said', (tester) async {
    final week = await tester.usualWeek();
    await tester.done(week.push, 0);
    final second = await tester.done(week.pull, 1);
    await tester.show(Scaffold(body: TrainingAsk(second)));
    await tester.answer();
    expect(find.textContaining('training days?'), findsNothing);
    final third = await tester.done(week.legs, 3);
    alert
      ..permitted = false
      ..grants = false;
    await tester.pumpWidget(const SizedBox());
    await tester.show(Scaffold(body: TrainingAsk(third)));
    await tester.answer();
    expect(find.text('Shall the phone tell you on training days?'), findsOneWidget);
    await tester.tapAndAnswer(find.text('Yes, tell me'));
    expect(settings.value.trainingAlert, isFalse);
    expect(find.textContaining('Allow notifications'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.show(Scaffold(body: TrainingAsk(third)));
    expect(find.textContaining('training days?'), findsNothing);
  });

  testWidgets('Settings has the switch, off at first', (tester) async {
    await tester.show(const SettingsPage());
    final row = find.text('Tell me on training days');
    await tester.scrollUntilVisible(row, 100, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tapAndAnswer(row);
    expect(settings.value.trainingAlert, isTrue);
  });
}
