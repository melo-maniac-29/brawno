import 'package:fit_app/library/player_view.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/workout_tab.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'library_support.dart';
import 'support.dart';

void main() {
  useRealStore();
  final fake = useFakeClips();

  const tab = Scaffold(body: WorkoutTab());

  testWidgets('with no routines it offers an empty workout and a new routine', (tester) async {
    await tester.load(tab);
    expect(find.text('Empty workout'), findsOneWidget);
    expect(find.text('New routine'), findsOneWidget);
    expect(find.textContaining('Start '), findsNothing);
  });

  testWidgets('shows the next routine, still until its 3D is ready', (tester) async {
    await tester.routine('Upper', [entry(bench), entry(row)]);
    await tester.routine('Legs', [entry('barbell-squat')]);
    await tester.load(tab);
    expect(find.text('Next'), findsOneWidget);
    expect(find.text('Upper'), findsOneWidget);
    expect(find.textContaining('2 exercises'), findsOneWidget);
    expect(find.text('Start Upper'), findsOneWidget);
    expect(find.text('Legs'), findsOneWidget);
    expect(find.byType(ExerciseImage), findsWidgets);
    expect(find.byType(PlayerView), findsNothing);

    fake.download.complete();
    await tester.answer();
    expect(tester.widget<PlayerView>(find.byType(PlayerView)).exercise, bench);
  });

  testWidgets('offline the still stays', (tester) async {
    await tester.routine('Upper', [entry(bench)]);
    await tester.load(tab);
    fake.download.completeError(Exception('offline'));
    await tester.answer();
    expect(find.byType(PlayerView), findsNothing);
    expect(find.byType(ExerciseImage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('less motion keeps the still and downloads nothing', (tester) async {
    await tester.routine('Upper', [entry(bench)]);
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    fake.download.complete();
    await tester.load(tab);
    expect(fake.asked, isEmpty);
    expect(find.byType(PlayerView), findsNothing);
  });

  testWidgets('a running workout is continued, not started again', (tester) async {
    final id = await tester.routine('Upper', [entry(bench)]);
    await tester.core(() => store.startWorkout(routineId: id, nowMs: 1000));
    await tester.load(tab);
    expect(find.text('Continue Upper'), findsOneWidget);
    expect(find.text('Start Upper'), findsNothing);
    expect(find.text('Empty workout'), findsNothing);
    expect(find.text('Upper'), findsNWidgets(2)); // the giant name, and still in the list
  });

  testWidgets('nothing overflows with a long name and text at 200%', (tester) async {
    await tester.routine('Upper body with extra arm work', [entry(bench)]);
    await tester.routine('Another very long routine name here', [entry(row), entry(bench), entry(row)]);
    await tester.load(tab, textScale: 2);
    expect(tester.takeException(), isNull);
  });
}
