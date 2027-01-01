import 'package:fit_app/library/exercise_picker.dart';
import 'package:fit_app/library/exercises_page.dart';
import 'package:fit_app/library/new_exercise.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' show Values;
import 'package:fit_app/ui/parts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../library_support.dart';
import '../support.dart';

class _UnavailablePlans extends ShippedPlans {
  @override
  Future<PlanResults> find(PlanFilter filter, {String? after, int limit = 20}) async =>
      throw StateError('Plan previews unavailable');
}

void main() {
  useRealStore();
  useFakeClips();

  Widget tab() => const ExercisesPage();

  final rows = find.byWidgetPredicate((w) => (w is KeyedSubtree || w is Semantics) && w.key is ValueKey<String>);
  List<String> listed(WidgetTester tester) => [
    for (final w in tester.widgetList(rows)) (w.key! as ValueKey<String>).value,
  ];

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
    expect(find.text('More'), findsOneWidget);
    expect(listed(tester).take(3), ['barbell-bench-press', 'barbell-squat', 'barbell-deadlift']);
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
    expect(find.text('More'), findsOneWidget);
    expect(find.text('You did these lately'), findsNothing);
    expect(find.text('Most common'), findsOneWidget);
    expect(listed(tester).take(3), ['barbell-bench-press', 'barbell-squat', 'barbell-deadlift']);
    expect(find.text('Chosen'), findsNothing);
    await tester.scrollUntilVisible(find.text('Push up'), 200, scrollable: find.byType(Scrollable).last);
    await tester.hit(find.text('Push up'));
    expect(find.text('Chosen'), findsOneWidget);
    await tester.hit(find.text('More'));
    await tester.hit(find.text('Cable'));
    await tester.hit(find.text('Back').first);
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
    // Tall enough for four rows under the body parts.
    tester.view.physicalSize = const Size(360, 1080);
    await tester.answer();
    expect(find.text('You did these lately'), findsOneWidget);
    expect(listed(tester).take(4), ['lat-pulldown', 'dumbbell-curl', bench, row]);
    await tester.hit(find.text('More'));
    await tester.hit(find.text('Cable'));
    // With a filter there are no headings, and one tap clears it.
    expect(find.text('You did these lately'), findsNothing);
    expect(find.text('Show all again'), findsOneWidget);
    expect(listed(tester).first, row);
    expect(find.text('Machine seated cable row'), findsOneWidget);
  });

  testWidgets('each heading appears once, also after doing an exercise that is not a common one', (tester) async {
    for (final (index, id) in ['archer-push-up', 'dead-bug', 'crunches', 'push-up'].indexed) {
      await tester.runAsync(() async {
        final time = index * 1000;
        await store.startWorkout(nowMs: time);
        final set = (await store.addExercises(exerciseIds: [id])).exercises.single.sets.first;
        await store.setValues(setId: set.id, values: const Values(reps: 5));
        await store.completeSet(setId: set.id, nowMs: time + 1);
        await store.finishWorkout(name: 'Lift', notes: '', endedMs: time + 2, updateRoutine: false);
      });
    }
    await tester.show(tab());
    // Tall enough for the lazy list to build every row.
    tester.view.physicalSize = const Size(360, 80000);
    await tester.answer();
    for (final heading in ['Most common', 'Other exercises']) {
      expect(find.text(heading), findsOneWidget);
    }
    final common = tester.getTopLeft(find.text('Most common')).dy;
    final other = tester.getTopLeft(find.text('Other exercises')).dy;
    expect(tester.getTopLeft(find.text('Glute bridge')).dy, inExclusiveRange(common, other));
    expect(tester.getTopLeft(find.text('Archer push-up')).dy, greaterThan(other));
  });

  testWidgets('equipment is offered by how many exercises use it, after Any and none', (tester) async {
    await tester.show(tab());
    await tester.hit(find.text('More'));
    double at(String label) => tester.getTopLeft(find.text(label).last).dy;
    // The four most have are pills on the page; the sheet holds the rest.
    for (final label in ['No equipment', 'Dumbbells', 'Barbell', 'Machine']) {
      expect(find.text(label), findsWidgets);
    }
    const first = ['Any', 'Bench', 'Cable'];
    final places = [
      for (final label in [...first, 'Suspension trainer', 'Kettlebell', 'Bands', 'Step or box']) at(label),
    ];
    expect(places, [...places]..sort());
    for (final label in ['Backpack', 'Battle ropes', 'Jump rope']) {
      expect(at('Other'), greaterThan(at(label)));
    }
  });

  testWidgets('searches all words and filters by group, building lazily', (tester) async {
    await tester.show(tab());
    expect(find.text('Search 695 exercises'), findsOneWidget);
    expect(rows.evaluate().length, lessThan(30));
    await tester.enterText(find.byType(TextField), 'press bench dumbbell');
    await tester.answer();
    expect(find.text('Dumbbell bench press'), findsOneWidget);

    await tester.hit(find.text('Legs').first);
    expect(find.text('Dumbbell bench press'), findsNothing);
    expect(find.text('Nothing called “press bench dumbbell”'), findsOneWidget);
    await tester.hit(find.text('Show all again'));
    expect(find.text('Dumbbell bench press'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'bench');
    await tester.answer();
    final matches = await tester.core(() => store.exercises(search: 'bench'));
    expect(listed(tester).take(3), matches.take(3).map((e) => e.id));
    expect(find.text('Most common'), findsNothing);
    await tester.enterText(find.byType(TextField), 'ez bar curl');
    await tester.answer();
    expect(find.text('Arms, EZ bar'), findsOneWidget);
  });

  testWidgets('searching takes the title away, and back clears it and keeps the place', (tester) async {
    await tester.show(tab());
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -600));
    await tester.answer();
    final before = listed(tester);
    await tester.hit(find.byType(TextField));
    expect(find.text('Exercises'), findsNothing);
    await tester.enterText(find.byType(TextField), 'bench');
    await tester.answer();
    await tester.hit(find.byTooltip('Clear the search'));
    expect(find.text('bench'), findsNothing);
    expect(find.byTooltip('Back'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'bench');
    await tester.answer();
    await tester.hit(find.byTooltip('Back'));
    expect(find.text('Exercises'), findsOneWidget);
    expect(find.text('bench'), findsNothing);
    expect(listed(tester), before);
  });

  testWidgets('nothing found offers to make it, with the name', (tester) async {
    await tester.show(tab());
    await tester.enterText(find.byType(TextField), 'sledge');
    await tester.answer();
    await tester.hit(find.text('Make “sledge”'));
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'sledge');
  });

  testWidgets('the part of the body of a row is the one the filter lists it under', (tester) async {
    final all = await tester.core(() => store.exercises(search: ''));
    for (final group in ['Chest', 'Back', 'Legs', 'Shoulders', 'Arms', 'Core']) {
      final listed = await tester.core(() => store.exercises(search: '', group: group));
      expect(
        {
          for (final e in all)
            if (muscleGroup(mainMuscle(e)) == group) e.id,
        },
        {for (final e in listed) e.id},
        reason: group,
      );
    }
    expect(plainMuscle('Front Delts'), 'front of the shoulders');
    expect(plainMuscle('Upper Back'), 'upper back');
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
    await tester.hit(find.byTooltip('Back'));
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
    VoidCallback? save() => tester.widget<BigButton>(find.widgetWithText(BigButton, 'Save')).onPressed;
    expect(save(), isNull);

    await tester.enterText(find.byType(TextField), 'Dumbbell bench press, slow');
    await tester.answer();
    await tester.hit(find.text('You count'));
    await tester.hit(find.text('Only times'));
    await tester.hit(find.widgetWithText(ValueRow, 'Dumbbell bench press'));
    await tester.hit(find.text('Which body part'));
    expect(find.text('Shoulders'), findsOneWidget);
    await tester.hit(find.text('Chest').last);
    await tester.hit(find.text('Save'));
    final saved = (await tester.core(() => store.exercises(search: 'slow'))).single;
    expect(saved.clipId, bench);
    expect(saved.muscles.single.name, 'Chest');
    expect(saved.kind.name, 'bodyweightReps');
  });

  testWidgets('no muscle is filled in by itself, and Save asks for one', (tester) async {
    await tester.show(const NewExercisePage(name: 'Row on Dad’s machine'));
    Future<int> saved() async => (await tester.core(() => store.exercises(search: 'dad'))).length;
    expect(find.text('Choose'), findsOneWidget);
    await tester.hit(find.text('Save'));
    expect(find.text('Upper back'), findsOneWidget, reason: 'the sheet of muscles is open');
    await tester.tapAt(const Offset(20, 20));
    await tester.answer();
    expect((await saved(), find.text('Choose').evaluate().length), (0, 1));
    await tester.hit(find.text('Save'));
    await tester.hit(find.text('Upper back'));
    final one = (await tester.core(() => store.exercises(search: 'dad'))).single;
    expect((one.muscles.single.name, one.clipId), ('Upper Back', null));
  });

  testWidgets('the muscle comes from the look-alike, unless the person chose one', (tester) async {
    await tester.show(const NewExercisePage());
    await tester.enterText(find.byType(TextField), 'Seated cable row');
    await tester.answer();
    final like = find.widgetWithText(ValueRow, 'Machine seated cable row');
    final muscle = mainMuscle(await tester.core(() => store.exercise(id: row)));
    final said = muscle[0] + muscle.substring(1).toLowerCase();
    expect(find.text('Choose'), findsOneWidget);
    await tester.hit(like);
    expect(find.text(said), findsOneWidget);
    await tester.hit(like);
    expect(find.text('Choose'), findsOneWidget, reason: 'it goes with the look-alike');
    await tester.hit(find.text('Which body part'));
    await tester.hit(find.text('Biceps'));
    await tester.hit(find.text('Look for another'));
    await tester.enterText(find.byType(TextField), 'machine seated cable row');
    await tester.answer();
    await tester.hit(find.text('Machine seated cable row'));
    expect(find.text('Biceps'), findsOneWidget);
  });

  testWidgets('typed words stand in the middle of a one-line search field at 200%', (tester) async {
    await tester.show(tab(), textScale: 2);
    tester.view.physicalSize = const Size(320, 568);
    await tester.answer();
    expect(find.text('Search'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'bench');
    await tester.answer();
    expect(tester.getSize(find.byType(TextField)).height, lessThan(90));
    final words = tester.getCenter(find.byType(EditableText)).dy;
    final cross = tester.getCenter(find.byTooltip('Clear the search')).dy;
    expect((words - cross).abs(), lessThan(2));
  });

  testWidgets('no name puts a slash between words', (tester) async {
    final all = await tester.core(() => store.exercises(search: ''));
    // "90/90" is the name of a stretch.
    expect([for (final e in all) e.name].where(RegExp(r'[A-Za-z] ?/ ?[A-Za-z]').hasMatch), isEmpty);
  });

  testWidgets('elbows that go wide are said plainly', (tester) async {
    final all = await tester.core(() => store.exercises(search: ''));
    final labels = [for (final e in all) ...e.mistakes.map((m) => m.label)];
    expect(labels, isNot(contains('Elbows flare out')));
    expect(
      (await tester.core(() => store.exercise(id: 'barbell-bench-press'))).mistakes.map((m) => m.label),
      contains('Elbows point out to the sides'),
    );
  });

  testWidgets('leaving a new exercise with a name asks first', (tester) async {
    await tester.show(
      Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const NewExercisePage())),
          child: const Text('open'),
        ),
      ),
    );
    await tester.hit(find.text('open'));
    await tester.hit(find.byTooltip('Back'));
    expect(find.byType(NewExercisePage), findsNothing, reason: 'nothing typed');
    await tester.hit(find.text('open'));
    await tester.enterText(find.byType(TextField), 'Sledge');
    await tester.answer();
    await tester.hit(find.byTooltip('Back'));
    expect(find.text('Leave without saving?'), findsOneWidget);
    await tester.hit(find.text('Go on with it'));
    expect(find.byType(NewExercisePage), findsOneWidget);
    await tester.hit(find.byTooltip('Back'));
    await tester.hit(find.text('Leave'));
    expect(find.byType(NewExercisePage), findsNothing);
  });

  testWidgets('nothing overflows with text at 200%', (tester) async {
    await tester.show(tab(), textScale: 2);
    expect(tester.takeException(), isNull);
    await tester.show(const NewExercisePage(), textScale: 2, dark: false);
    expect(tester.takeException(), isNull);
  });
}
