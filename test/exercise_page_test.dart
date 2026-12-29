import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/library/player_view.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Theme;

import 'library_support.dart';
import 'support.dart';

void main() {
  useRealStore();
  final fake = useFakeClips();

  Future<Exercise> custom(WidgetTester tester, {String? clip}) => tester.core(
    () => store.createExercise(
      new_: NewExercise(name: 'My press', kind: Kind.weightReps, muscle: 'Chest', clipId: clip),
    ),
  );

  testWidgets('shows the download, its failure and Try again', (tester) async {
    await tester.show(const ExercisePage(bench));
    expect(find.text('Downloading 3D'), findsOneWidget);
    expect(find.byType(PlayerView), findsNothing);

    fake.download.completeError(Exception('offline'));
    await tester.answer();
    expect(find.textContaining('could not be downloaded'), findsOneWidget);

    fake.reset();
    await tester.hit(find.text('Try again'));
    fake.download.complete();
    await tester.answer();
    expect(tester.widget<PlayerView>(find.byType(PlayerView)).exercise, bench);
  });

  testWidgets('says how far the download is, in bytes that have arrived', (tester) async {
    await tester.show(const ExercisePage(bench), textScale: 2);
    fake.bytes = (got: 1400000, total: 3500000);
    clips.received.value++;
    await tester.pump();
    expect(find.text('Downloading 3D, 1.4 of 3.5 MB'), findsOneWidget);
    expect(tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value, 0.4);
    expect(tester.takeException(), isNull);
  });

  testWidgets('switches between mistakes and uses the chosen body', (tester) async {
    addTearDown(
      () => settings.value = const Settings(
        theme: Theme.system,
        pounds: false,
        miles: false,
        restS: 90,
        keepAwake: true,
        femaleBody: false,
        welcomed: true,
        pointedOut: false,
        noAlerts: false,
      ),
    );
    settings.value = const Settings(
      theme: Theme.system,
      pounds: false,
      miles: false,
      restS: 90,
      keepAwake: true,
      femaleBody: true,
      welcomed: true,
      pointedOut: false,
      noAlerts: false,
    );
    fake.download.complete();
    await tester.show(const ExercisePage(bench));
    expect(fake.asked, contains('$bench female'));
    final mistake = (await tester.core(() => store.exercise(id: bench))).mistakes.first;
    // Under its own heading, so a mistake is never read as advice.
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('Common mistakes, tap to see'), greaterThan(top('Good form')));
    expect(top('Common mistakes, tap to see'), lessThan(top(mistake.label)));
    await tester.hit(find.text(mistake.label));
    expect(tester.widget<PlayerView>(find.byType(PlayerView)).mistake, mistake.id);
    await tester.hit(find.text('Good form'));
    expect(tester.widget<PlayerView>(find.byType(PlayerView)).mistake, isNull);
  });

  testWidgets('a custom exercise borrows the movement and its mistakes', (tester) async {
    fake.download.complete();
    final mine = await custom(tester, clip: bench);
    await tester.show(ExercisePage(mine.id));
    expect(fake.asked, contains('$bench male'));
    final mistake = (await tester.core(() => store.exercise(id: bench))).mistakes.first;
    expect(find.text(mistake.label), findsOneWidget);
  });

  testWidgets('without a clip it shows the muscles, and deleting asks first', (tester) async {
    final mine = await custom(tester);
    await tester.show(
      Builder(
        builder: (context) => TextButton(onPressed: () => openExercise(context, mine.id), child: const Text('open')),
      ),
    );
    await tester.hit(find.text('open'));
    expect(fake.asked, isEmpty);
    expect(find.byType(PlayerView), findsNothing);
    expect(find.text('Chest'), findsOneWidget);

    await tester.hit(find.text('Delete exercise'));
    expect(find.text('Delete My press?'), findsOneWidget);
    await tester.hit(find.text('Cancel'));
    expect(await tester.core(() => store.exercises(search: 'my press')), hasLength(1));
    await tester.hit(find.text('Delete exercise'));
    await tester.hit(find.text('Delete'));
    expect(await tester.core(() => store.exercises(search: 'my press')), isEmpty);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('past sets are one tap away', (tester) async {
    await tester.core(() async {
      var workout = await store.startWorkout(nowMs: 1000);
      workout = await store.addExercises(exerciseIds: [bench]);
      final set = workout.exercises.single.sets.first;
      await store.setValues(setId: set.id, values: const Values(weightGrams: 22500, reps: 10));
      await store.completeSet(setId: set.id, nowMs: 2000);
      await store.finishWorkout(name: 'Push', notes: '', endedMs: 3000, updateRoutine: false);
    });
    await tester.show(const ExercisePage(bench));
    await tester.hit(find.text('Your history'));
    await tester.scrollUntilVisible(find.text('Recent'), 100, scrollable: find.byType(Scrollable).last);
    expect(find.text('22.5 kg × 10'), findsWidgets);
  });

  testWidgets('an unknown exercise says so in plain words', (tester) async {
    await tester.show(const ExercisePage('nothing'));
    expect(find.text('That exercise does not exist'), findsOneWidget);
  });

  testWidgets('nothing overflows with text at 200%', (tester) async {
    await tester.show(const ExercisePage(bench), textScale: 2, dark: false);
    fake.download.completeError(Exception('offline'));
    await tester.answer();
    expect(tester.takeException(), isNull);
  });
}
