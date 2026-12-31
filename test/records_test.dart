import 'package:fit_app/progress/records.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/live_page.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/you/past_workout_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'live_support.dart';
import 'live_ui.dart';
import 'progress_data.dart';
import 'support.dart';

void main() {
  useLiveModel();

  /// A first workout at 20 kg, then one running with a heavier first set.
  Future<void> heavier(WidgetTester tester, {int rest = 90, double textScale = 1}) async {
    await tester.runAsync(() async {
      await lifted(DateTime(2026, 12, 1));
      clock = DateTime(2026, 12, 29).millisecondsSinceEpoch;
      await live.start(await saveRoutine([item(bench, List.filled(2, planned(grams: 20000, reps: 10, rest: rest)))]));
      final set = live.benchSets.first;
      await live.setValues(set.id, (_) => const Values(weightGrams: 25000, reps: 10));
    });
    await tester.show(const LivePage(), textScale: textScale);
    if (textScale > 1) tester.view.physicalSize = const Size(320, 700);
    await tester.pump();
    await tester.pump(Settle.time);
  }

  Future<void> act(WidgetTester tester, Future<Object?> Function() change) async {
    await tester.runAsync(change);
    await tester.answer();
  }

  testWidgets('with rest disabled the record stays until undo', (tester) async {
    await heavier(tester, rest: 0);
    final id = live.benchSets.first.id;
    await act(tester, () => live.complete(id));
    expect(live.restLeft, isNull);
    expect(find.textContaining('eaviest yet'), findsOneWidget);
    await tester.pump(Settle.time);
    await tester.tap(find.text('Undo'));
    await tester.answer();
    expect(live.setById(id)!.doneAtMs, isNull);
    expect(find.textContaining('eaviest yet'), findsNothing);
  });

  testWidgets('a new record shows once under its set through rest and goes on undo', (tester) async {
    final handle = tester.ensureSemantics();
    await heavier(tester);
    expect(find.textContaining('yet'), findsNothing);
    await act(tester, () => live.complete(live.benchSets.first.id));
    expect(find.textContaining('eaviest yet'), findsOneWidget);
    // Said once, by a region that speaks up when it appears.
    final spoken = find.byWidgetPredicate((w) => w is Semantics && w.properties.liveRegion == true);
    expect(find.descendant(of: spoken, matching: find.textContaining('Heaviest yet, 25 kg')), findsOneWidget);
    await act(tester, live.skipRest);
    expect(find.textContaining('eaviest yet'), findsOneWidget);
    await act(tester, () => live.undo(live.benchSets.first.id));
    expect(find.textContaining('eaviest yet'), findsNothing);
    handle.dispose();
  });

  testWidgets('the saved page and the past workout list it, and 200% text fits', (tester) async {
    await heavier(tester, textScale: 2);
    await act(tester, () => live.complete(live.benchSets.first.id));
    expect(tester.takeException(), isNull);
    await act(tester, live.skipRest);
    await tester.pump(Settle.time);
    await tester.finishNow();
    await tester.hit(find.widgetWithText(BigButton, 'Finish').last);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Your best so far'), findsOneWidget);
    expect(find.text('25 kg, before 20 kg'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final id = await tester.runAsync(() async => (await store.workouts(limit: 1)).single.id);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.show(PastWorkoutPage(id: id!), textScale: 2);
    expect(find.byType(NewRecords), findsOneWidget);
    expect(find.text('Your best on that day'), findsOneWidget);
    expect(find.text('Dumbbell bench press, 25 kg'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('several exercises with records are listed, each with its most telling one', (tester) async {
    final workout = await tester.runAsync(() async {
      await lifted(DateTime(2026, 12, 1));
      await lifted(DateTime(2026, 12, 2), exercise: pulldown);
      await lifted(DateTime(2026, 12, 3), grams: 25000, reps: 8);
      final id = await lifted(DateTime(2026, 12, 4), exercise: pulldown, reps: 12);
      final running = await store.workout(id: id);
      final both = await lifted(DateTime(2026, 12, 5), grams: 30000);
      return (running, await store.workout(id: both));
    });
    expect(newRecords(workout!.$1).single.record, startsWith('Best weight and times together, '));
    expect(newRecords(workout.$2).single.record, 'Heaviest yet, 30 kg');
  });
}
