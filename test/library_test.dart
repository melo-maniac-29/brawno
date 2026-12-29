import 'package:fit_app/library/exercise_picker.dart';
import 'package:fit_app/library/library_tab.dart';
import 'package:fit_app/library/new_exercise.dart';
import 'package:fit_app/library/plan_frequency.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' show Values;
import 'package:fit_app/ui/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../tool/plan_frequency.dart';
import 'library_support.dart';
import 'support.dart';

class _UnavailablePlans extends ShippedPlans {
  @override
  Future<PlanResults> find(PlanFilter filter, {String? after, int limit = 20}) async =>
      throw StateError('Plan previews unavailable');
}

void main() {
  useRealStore();
  useFakeClips();

  Widget tab() => const Scaffold(body: LibraryTab());

  test('exercise frequencies match the shipped plans', () {
    expect(planFrequency, countExercises(), reason: 'Run dart tool/plan_frequency.dart');
  });

  List<String> pictures(WidgetTester tester) =>
      tester.widgetList<ExerciseImage>(find.byType(ExerciseImage)).map((image) => image.id).toList();

  testWidgets('cold picker ranks, searches and selects without loading plans', (tester) async {
    final saved = plans;
    addTearDown(() => plans = saved);
    plans = _UnavailablePlans();
    List<String>? chosen;
    await tester.show(
      Builder(
        builder: (context) =>
            TextButton(onPressed: () async => chosen = await pickExercises(context), child: const Text('open')),
      ),
    );
    await tester.hit(find.text('open'));
    expect(find.text('Equipment'), findsOneWidget);
    expect(pictures(tester).take(3), ['dead-bug', 'dumbbell-row-bilateral', 'push-up']);
    await tester.enterText(find.byType(TextField), 'dumbbell bench press');
    await tester.answer();
    await tester.hit(find.text('Dumbbell bench press'));
    await tester.hit(find.text('Add 1 exercise'));
    expect(chosen, [bench]);
  });

  testWidgets('selection survives filtering', (tester) async {
    List<String>? chosen;
    await tester.show(
      Builder(
        builder: (context) =>
            TextButton(onPressed: () async => chosen = await pickExercises(context), child: const Text('open')),
      ),
    );
    await tester.hit(find.text('open'));
    expect(find.text('Equipment'), findsOneWidget);
    expect(find.text('You did these lately'), findsNothing);
    expect(find.text('Most common'), findsOneWidget);
    expect(pictures(tester).take(3), ['dead-bug', 'dumbbell-row-bilateral', 'push-up']);
    expect(find.byIcon(Icons.check_box_outline_blank), findsWidgets);
    await tester.hit(find.text('Push up'));
    expect(find.byIcon(Icons.check_box), findsOneWidget);
    await tester.hit(find.text('Equipment'));
    await tester.hit(find.text('Cable'));
    await tester.hit(find.text('Muscle'));
    await tester.hit(find.text('Back'));
    expect(find.text('Push up'), findsNothing);
    await tester.hit(find.text('Machine seated cable row'));
    expect(find.text('Add 2 exercises'), findsOneWidget);
    await tester.hit(find.text('Add 2 exercises'));
    expect(chosen, ['push-up', row]);
  });

  testWidgets('three recent matches precede common rows without repeats', (tester) async {
    for (final (index, id) in [row, bench, 'dumbbell-curl', 'lat-pulldown'].indexed) {
      await tester.runAsync(() async {
        final time = index * 1000;
        await store.startWorkout(nowMs: time);
        final set = (await store.addExercises(exerciseIds: [id])).exercises.single.sets.first;
        await store.setValues(setId: set.id, values: const Values(weightGrams: 20000, reps: 5));
        await store.completeSet(setId: set.id, nowMs: time + 1);
        await store.finishWorkout(name: 'Lift', notes: '', endedMs: time + 2, updateRoutine: false);
      });
    }
    await tester.show(tab());
    expect(find.text('You did these lately'), findsOneWidget);
    expect(pictures(tester).take(4), ['lat-pulldown', 'dumbbell-curl', bench, 'dead-bug']);
    await tester.hit(find.text('Equipment'));
    await tester.hit(find.text('Cable'));
    expect(find.text('You did these lately'), findsOneWidget);
    expect(pictures(tester).first, row);
    expect(find.text('Machine seated cable row'), findsOneWidget);
  });

  testWidgets('searches all words and filters by group, building lazily', (tester) async {
    await tester.show(tab());
    expect(find.text('Search 680 exercises'), findsOneWidget);
    expect(find.byType(ExerciseImage).evaluate().length, lessThan(30));
    await tester.enterText(find.byType(TextField), 'press bench dumbbell');
    await tester.answer();
    expect(find.text('Dumbbell bench press'), findsOneWidget);

    await tester.hit(find.text('Muscle'));
    await tester.hit(find.text('Legs'));
    expect(find.text('Dumbbell bench press'), findsNothing);
    expect(find.textContaining('Nothing found'), findsOneWidget);
    await tester.hit(find.text('Clear filters'));
    expect(find.text('Dumbbell bench press'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'bench');
    await tester.answer();
    final matches = await tester.core(() => store.exercises(search: 'bench'));
    expect(pictures(tester).take(3), matches.take(3).map((e) => e.id));
    expect(find.text('Most common'), findsNothing);
  });

  testWidgets('New opens custom exercise creation from the library', (tester) async {
    await tester.show(tab());
    await tester.hit(find.text('New'));
    expect(find.byType(NewExercisePage), findsOneWidget);
  });

  testWidgets('a picker counts what was chosen and returns it in that order', (tester) async {
    List<String>? chosen;
    await tester.show(
      Builder(
        builder: (context) =>
            TextButton(onPressed: () async => chosen = await pickExercises(context), child: const Text('open')),
      ),
    );
    await tester.hit(find.text('open'));
    await tester.enterText(find.byType(TextField), 'dumbbell bench press');
    await tester.answer();
    await tester.hit(find.text('Dumbbell bench press'));
    expect(find.text('Add 1 exercise'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'machine seated cable row');
    await tester.answer();
    await tester.hit(find.text('Machine seated cable row'));
    await tester.hit(find.text('Add 2 exercises'));
    expect(chosen, [bench, row]);
  });

  testWidgets('a single picker returns at once, and going back returns nothing', (tester) async {
    final chosen = <List<String>>[];
    await tester.show(
      Builder(
        builder: (context) => TextButton(
          onPressed: () async => chosen.add(await pickExercises(context, single: true)),
          child: const Text('open'),
        ),
      ),
    );
    await tester.hit(find.text('open'));
    await tester.hit(find.text('Cancel'));
    await tester.hit(find.text('open'));
    await tester.enterText(find.byType(TextField), 'dumbbell bench press');
    await tester.answer();
    await tester.hit(find.text('Dumbbell bench press'));
    expect(chosen, [
      <String>[],
      [bench],
    ]);
  });

  testWidgets('a new exercise needs a name, then is saved with its movement', (tester) async {
    await tester.show(const NewExercisePage());
    await tester.hit(find.text('Save'));
    expect(find.text('Give the exercise a name'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Dumbbell bench press, slow');
    await tester.answer();
    await tester.hit(find.text('Reps only'));
    await tester.hit(find.bySemanticsLabel('Borrow Dumbbell bench press'));
    await tester.hit(find.text('Save'));
    final saved = (await tester.core(() => store.exercises(search: 'slow'))).single;
    expect(saved.clipId, bench);
    expect(saved.muscles.single.name, 'Chest');
    expect(saved.kind.name, 'bodyweightReps');
  });

  testWidgets('nothing overflows with text at 200%', (tester) async {
    await tester.show(tab(), textScale: 2);
    expect(tester.takeException(), isNull);
    await tester.show(const NewExercisePage(), textScale: 2, dark: false);
    expect(tester.takeException(), isNull);
  });
}
