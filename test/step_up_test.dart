// The one line that says why more weight is offered.
import 'package:fit_app/app.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/live_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Size;

import 'live_support.dart';
import 'support.dart';

/// Bench press for 6 to 10, done once with these reps at 65 kg, and started again.
Future<void> again(List<int> reps) async {
  const range = PlannedSet(setType: SetType.normal, target: Values(reps: 6), repsMax: 10, restS: 0);
  final routine = await saveRoutine([item(bench, List.filled(reps.length, range))]);
  final first = await store.startWorkout(routineId: routine, nowMs: 1);
  for (final (i, set) in first.exercises.single.sets.indexed) {
    await store.setValues(
      setId: set.id,
      values: Values(weightGrams: 65000, reps: reps[i]),
    );
    await store.completeSet(setId: set.id, nowMs: 2);
  }
  await store.finishWorkout(name: 'x', notes: '', endedMs: 3, updateRoutine: false);
  await live.start(routine);
}

void main() {
  useLiveModel();
  setUp(() async => settings.value = await store.settings());

  for (final (reps, line) in [
    ([10, 10, 10], 'Last time 3 × 10. Try 2.5 kg more.'),
    ([11, 10, 12], 'Last time 11, 10, 12. Try 2.5 kg more.'),
  ]) {
    testWidgets('says "$line"', (tester) async {
      await tester.runAsync(() => again(reps));
      await tester.show(const LivePage());
      expect(find.text(line), findsOneWidget);
    });
  }

  testWidgets('says nothing otherwise', (tester) async {
    await tester.runAsync(() => again([10, 10, 9]));
    await tester.show(const LivePage());
    expect(find.textContaining('Last time 1'), findsNothing);
    expect(find.textContaining('more.'), findsNothing);
  });

  testWidgets('in pounds, and whole at 200% on a small phone', (tester) async {
    await tester.runAsync(() async {
      await changeSettings(settings.value.change(pounds: true));
      await again([10, 10, 10]);
    });
    tester.view.physicalSize = const Size(320, 640);
    await tester.show(const LivePage(), textScale: 2);
    tester.view.physicalSize = const Size(320, 640);
    await tester.pump();
    // 65 kg is 143.3 lb, and 147.5 can be loaded.
    expect(find.text('Last time 3 × 10. Try 4.2 lb more.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
