// The one line that says why more weight is offered.
import 'package:fit_app/app.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/live_page.dart';
import 'package:fit_app/workout/set_words.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show Int64List;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Size;

import '../live_support.dart';
import '../support.dart';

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

  for (final (reps, why) in [
    ([10, 10, 10], 'You did all 10, three times. Try 2.5 kg more.'),
    ([11, 10, 12], 'You reached the number in every set. Try 2.5 kg more.'),
  ]) {
    testWidgets('says "$why"', (tester) async {
      await tester.runAsync(() => again(reps));
      await tester.show(const LivePage());
      expect(find.textContaining(': 65 kg, ${reps.first} times'), findsOneWidget);
      expect(find.text(why), findsOneWidget);
    });
  }

  test('the reason says what was done, from the sets themselves', () {
    Exercise of(String id) => Exercise(
      id: id,
      name: id,
      equipment: const [],
      kind: Kind.weightReps,
      muscles: const [],
      mistakes: const [],
      custom: false,
    );
    expect(reachedWords(of(bench), [10, 10, 10]), 'You did all 10, three times.');
    expect(reachedWords(of(bench), [12, 12]), 'You did all 12, twice.');
    expect(reachedWords(of(bench), [8]), 'You did all 8.');
    expect(reachedWords(of(bench), [10, 10, 10, 10, 10, 10]), 'You did all 10, 6 times.');
    expect(reachedWords(of(bench), [11, 10, 12]), 'You reached the number in every set.');
    expect(reachedWords(of(bench), const []), 'You reached the number in every set.');
    // One side and then the other.
    expect(isOneSided('single-arm-dumbbell-row'), isTrue);
    expect(reachedWords(of('single-arm-dumbbell-row'), [10, 10, 10]), 'You did all 10 each side, three times.');
  });

  testWidgets('says nothing otherwise', (tester) async {
    await tester.runAsync(() => again([10, 10, 9]));
    await tester.show(const LivePage());
    expect(find.textContaining(': 65 kg, 10 times'), findsOneWidget);
    expect(find.textContaining('more.'), findsNothing);
  });

  testWidgets('a step that is not a clean number names the weight, whole at 200% on a small phone', (tester) async {
    await tester.runAsync(() async {
      await changeSettings(settings.value.change(pounds: true));
      await again([10, 10, 10]);
    });
    tester.view.physicalSize = const Size(320, 640);
    await tester.show(const LivePage(), textScale: 2);
    tester.view.physicalSize = const Size(320, 640);
    await tester.pump();
    // 65 kg is 143.3 lb, and 147.5 can be loaded.
    expect(find.text('You did all 10, three times. Try 147.5 lb.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('the step is named where it is clean, and the weight where it is not', () async {
    final press = await store.exercise(id: bench);
    final help = await store.exercise(id: 'machine-assisted-pull-up');
    String said(Exercise e, int last, int step) =>
        reasonFor(e, StepUp(lastWeightGrams: last, lastReps: Int64List.fromList([10]), stepGrams: step));
    int pounds(num n) => (n * 453.59237).round();
    expect(said(press, 65000, 2500), 'You did all 10. Try 2.5 kg more.');
    expect(said(press, 22200, 2300), 'You did all 10. Try 24.5 kg.');
    expect(said(help, 30000, -2500), 'You did all 10. Try 2.5 kg less help.');
    await changeSettings(settings.value.change(pounds: true));
    expect(said(press, pounds(135), pounds(140) - pounds(135)), 'You did all 10. Try 5 lb more.');
    expect(said(press, 43000, pounds(100) - 43000), 'You did all 10. Try 100 lb.');
    expect(said(help, 30000, pounds(60) - 30000), 'You did all 10. Try 60 lb of help.');
  });
}
