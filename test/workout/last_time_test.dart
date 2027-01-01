// "Last time" shows a working set, not the warm-up before it.
import 'package:fit_app/app.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/live_page.dart';
import 'package:fit_app/workout/routine_page.dart';
import 'package:flutter_test/flutter_test.dart';

import '../live_support.dart';
import '../support.dart';

PlannedSet set_(SetType type) => PlannedSet(setType: type, target: const Values(), restS: 0);

/// Bench press done once: a warm-up at 32.5 kg, then 65 kg.
Future<int> doneOnce() async {
  final routine = await saveRoutine([
    item(bench, [set_(SetType.warmUp), set_(SetType.normal)]),
  ]);
  final workout = await store.startWorkout(routineId: routine, nowMs: 1);
  for (final (i, set) in workout.exercises.single.sets.indexed) {
    await store.setValues(
      setId: set.id,
      values: Values(weightGrams: [32500, 65000][i], reps: 10),
    );
    await store.completeSet(setId: set.id, nowMs: 2);
  }
  await store.finishWorkout(name: 'x', notes: '', endedMs: 3, updateRoutine: false);
  return routine;
}

void main() {
  useLiveModel();
  setUp(() async => settings.value = await store.settings());

  testWidgets('on a routine', (tester) async {
    late int routine;
    await tester.runAsync(() async => routine = await doneOnce());
    await tester.show(RoutinePage(routine));
    expect(find.text('Last time 65 kg'), findsOneWidget);
  });

  testWidgets('where a machine is taken', (tester) async {
    await tester.runAsync(() async {
      await doneOnce();
      await live.start(
        await saveRoutine([
          item(pulldown, [set_(SetType.normal)], alternatives: [bench]),
        ]),
      );
    });
    await tester.show(const LivePage());
    await tester.pump(Settle.time);
    await tester.ensureVisible(find.text('Machine taken?'));
    await tester.pump();
    await tester.tap(find.text('Machine taken?'));
    await tester.answer();
    expect(find.text('Last time 65 kg × 10'), findsOneWidget);
  });
}
