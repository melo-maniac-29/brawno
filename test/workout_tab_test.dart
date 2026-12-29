import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/workout_tab.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'library_support.dart';
import 'support.dart';

void main() {
  useRealStore();
  useFakeClips();

  const tab = Scaffold(body: WorkoutTab());

  testWidgets('with no routines it offers an empty workout and a new routine', (tester) async {
    await tester.load(tab);
    expect(find.text('Empty workout'), findsOneWidget);
    expect(find.text('New routine'), findsOneWidget);
    expect(find.textContaining('Start '), findsNothing);
  });

  testWidgets('shows the next routine', (tester) async {
    await tester.routine('Upper', [entry(bench), entry(row)]);
    await tester.routine('Legs', [entry('barbell-squat')]);
    await tester.load(tab);
    expect(find.text('Next'), findsOneWidget);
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
    expect(find.text('Empty workout'), findsNothing);
    expect(find.text('Upper'), findsOneWidget); // the giant name only, not again in the list
    expect(find.text('Legs'), findsOneWidget);
  });

  Future<List<String>> order(WidgetTester tester) async => [for (final r in await tester.core(store.routines)) r.name];

  Future<void> three(WidgetTester tester) async {
    for (final name in ['A', 'B', 'C']) {
      await tester.routine(name, [entry(bench)]);
    }
  }

  testWidgets('a routine is dragged to another place', (tester) async {
    await three(tester);
    await tester.load(tab);
    final gesture = await tester.startGesture(tester.getCenter(find.text('C')));
    await tester.pump(kLongPressTimeout + kPressTimeout);
    for (var step = 0; step < 7; step++) {
      await gesture.moveBy(const Offset(0, -20));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    await tester.answer();
    expect(await order(tester), ['A', 'C', 'B']);
    expect(tester.getTopLeft(find.text('C')).dy, lessThan(tester.getTopLeft(find.text('B')).dy));
  });

  testWidgets('a screen reader moves a routine up and down', (tester) async {
    await three(tester);
    await tester.load(tab, textScale: 2);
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

  testWidgets('nothing overflows with a long name and text at 200%', (tester) async {
    await tester.routine('Upper body with extra arm work', [entry(bench)]);
    await tester.routine('Another very long routine name here', [entry(row), entry(bench), entry(row)]);
    await tester.load(tab, textScale: 2);
    expect(tester.takeException(), isNull);
  });
}
