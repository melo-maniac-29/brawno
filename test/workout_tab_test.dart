import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/live_page.dart';
import 'package:fit_app/workout/routine_page.dart';
import 'package:fit_app/workout/workout_tab.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'library_support.dart';
import 'live_support.dart' show useLiveModel;
import 'support.dart';

void main() {
  useLiveModel();

  const tab = Scaffold(body: WorkoutTab());

  testWidgets('with no routines it offers an empty workout and a new routine', (tester) async {
    await tester.load(tab);
    expect(find.text('Empty workout'), findsOneWidget);
    expect(find.text('New routine'), findsOneWidget);
    expect(find.textContaining('Start '), findsNothing);
  });

  testWidgets('Start Legs opens Legs', (tester) async {
    await tester.routine('Upper', [entry(bench)]);
    final legs = await tester.routine('Legs', [entry('barbell-squat')]);
    await tester.load(tab);
    expect(find.bySemanticsLabel('Start Legs'), findsOneWidget);
    expect(find.text('Start'), findsOneWidget);
    await tester.hit(find.bySemanticsLabel('Start Legs'));
    expect(find.byType(LivePage), findsOneWidget);
    expect(await tester.core(store.activeRoutine), legs);
  });

  testWidgets('a running workout survives another Start', (tester) async {
    final upper = await tester.routine('Upper', [entry(bench)]);
    await tester.routine('Legs', [entry('barbell-squat')]);
    await tester.core(() => store.startWorkout(routineId: upper, nowMs: 1000));
    await tester.core(live.load);
    final running = live.workout!.id;
    await tester.load(tab);
    await tester.hit(find.bySemanticsLabel('Start Legs'));
    expect(find.byType(LivePage), findsOneWidget);
    expect(find.text('A workout is already running. Finish it first.'), findsOneWidget);
    expect(await tester.core(store.activeRoutine), upper);
    expect((await tester.core(store.activeWorkout))!.id, running);
  });

  testWidgets('an empty workout starts from below the suggested routine', (tester) async {
    await tester.routine('Upper', [entry(bench)]);
    await tester.load(tab);
    await tester.hit(find.text('Start empty workout'));
    expect(find.byType(LivePage), findsOneWidget);
    expect((await tester.core(store.activeWorkout))!.exercises, isEmpty);
  });

  testWidgets('a tap on a row opens its details', (tester) async {
    await tester.routine('Upper', [entry(bench)]);
    await tester.routine('Legs', [entry('barbell-squat')]);
    await tester.load(tab);
    await tester.hit(find.text('Legs'));
    expect(find.byType(RoutinePage), findsOneWidget);
    expect(await tester.core(store.activeWorkout), isNull);
  });

  testWidgets('shows the next routine', (tester) async {
    await tester.routine('Upper', [entry(bench), entry(row)]);
    await tester.routine('Legs', [entry('barbell-squat')]);
    await tester.load(tab);
    expect(find.text('Next in your plan'), findsOneWidget);
    expect(find.text('My routines'), findsOneWidget);
    expect(find.bySemanticsLabel('New routine'), findsOneWidget);
    expect(find.text('Barbell squat'), findsOneWidget); // what is in Legs
    expect(find.text('Upper'), findsOneWidget);
    expect(find.textContaining('2 exercises'), findsOneWidget);
    expect(find.text('Start Upper'), findsOneWidget);
    expect(find.text('Legs'), findsOneWidget);
    expect(find.byType(ExerciseImage), findsWidgets);
  });

  testWidgets('a running workout is continued, not started again', (tester) async {
    final id = await tester.routine('Upper', [entry(bench)]);
    await tester.routine('Legs', [entry('barbell-squat')]);
    await tester.core(() => store.startWorkout(routineId: id, nowMs: 1000));
    await tester.load(tab);
    expect(find.text('Continue Upper'), findsOneWidget);
    expect(find.text('Start Upper'), findsNothing);
    expect(find.text('Start empty workout'), findsNothing);
    expect(find.text('Upper'), findsOneWidget); // the giant name only, not again in the list
    expect(find.text('Legs'), findsOneWidget);
  });

  Future<List<String>> order(WidgetTester tester) async => [for (final r in await tester.core(store.routines)) r.name];

  Future<void> three(WidgetTester tester) async {
    for (final name in ['A', 'B', 'C']) {
      await tester.routine(name, [entry(bench)]);
    }
  }

  testWidgets('a routine is dragged to another place and still starts itself', (tester) async {
    await three(tester);
    final ids = [for (final r in await tester.core(store.routines)) r.id];
    await tester.load(tab);
    final way = tester.getCenter(find.text('B')).dy - tester.getCenter(find.text('C')).dy;
    final gesture = await tester.startGesture(tester.getCenter(find.text('C')));
    await tester.pump(kLongPressTimeout + kPressTimeout);
    for (var step = 0; step < 10; step++) {
      await gesture.moveBy(Offset(0, way / 10));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    await tester.answer();
    expect([for (final r in await tester.core(store.routines)) r.id], [ids[0], ids[2], ids[1]]);
    expect(tester.getTopLeft(find.text('C')).dy, lessThan(tester.getTopLeft(find.text('B')).dy));
    await tester.hit(find.bySemanticsLabel('Start C'));
    expect(await tester.core(store.activeRoutine), ids[2]);
  });

  testWidgets('a screen reader moves a routine up and down', (tester) async {
    await three(tester);
    await tester.load(tab, textScale: 2);
    tester.view.physicalSize = const Size(360, 2000); // every row built, however tall
    await tester.pumpAndSettle();
    Future<void> act(String routine, String action) async {
      await tester.ensureVisible(find.text(routine));
      await tester.pumpAndSettle();
      final node = tester.getSemantics(find.text(routine));
      tester.binding.performSemanticsAction(
        SemanticsActionEvent(
          type: SemanticsAction.customAction,
          viewId: tester.view.viewId,
          nodeId: node.id,
          arguments: CustomSemanticsAction.getIdentifier(CustomSemanticsAction(label: action)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.answer();
    }

    final semantics = tester.ensureSemantics();
    await act('C', 'Move up');
    expect(await order(tester), ['A', 'C', 'B']);
    await act('C', 'Move down');
    expect(await order(tester), ['A', 'B', 'C']);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  for (final dark in [true, false]) {
    testWidgets('fits 320 px with text at 200%, ${dark ? 'dark' : 'light'}, with labelled 48 dp controls', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.routine('Upper body with extra arm work', [entry(bench)]);
      await tester.routine('Another very long routine name here', [entry(row), entry(bench), entry(row)]);
      await tester.load(tab, textScale: 2, dark: dark);
      tester.view.physicalSize = const Size(320, 640);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final start = find.bySemanticsLabel('Start Another very long routine name here');
      await tester.scrollUntilVisible(start, 200, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(start);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
    });
  }
}
