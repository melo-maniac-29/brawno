import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/library/player_view.dart';
import 'package:fit_app/progress/graph.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:flutter/services.dart';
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
    expect(find.text('Loading the movement'), findsOneWidget);
    expect(find.byType(PlayerView), findsNothing);

    fake.download.completeError(Exception('offline'));
    await tester.answer();
    // The moving picture plays meanwhile, so only turning is missing.
    expect(find.text('To turn the figure by hand, connect to the internet once.'), findsOneWidget);

    fake.reset();
    await tester.hit(find.text('Try again'));
    fake.download.complete();
    await tester.answer();
    expect(tester.widget<PlayerView>(find.byType(PlayerView)).exercise, bench);
  });

  testWidgets('"Drag to turn" stands there only when there is a figure to turn', (tester) async {
    Finder hint() => find.text('Drag to turn');
    var id = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform_views, (call) async {
      if (call.method == 'create') id = (call.arguments as Map)['id'] as int;
      return call.method == 'create' ? 1 : null;
    });
    await tester.show(const ExercisePage(bench), textScale: 2);
    tester.view.physicalSize = const Size(320, 568);
    await tester.pump();
    expect(hint(), findsNothing, reason: 'loading');
    expect(find.bySemanticsLabel(RegExp('Drag to turn')), findsNothing);
    fake.download.completeError(Exception('offline'));
    await tester.answer();
    expect(hint(), findsNothing, reason: 'without internet');

    fake.reset();
    await tester.hit(find.text('Try again'));
    fake.download.complete();
    await tester.answer();
    expect(hint(), findsNothing, reason: 'the player is not ready yet');
    await playerSays(tester, id, 'ready');
    expect(hint(), findsOneWidget);
    await playerSays(tester, id, 'error');
    expect(hint(), findsNothing, reason: 'this phone cannot show it');
  });

  testWidgets('without a moving picture, says the movement needs the internet', (tester) async {
    await tester.show(const ExercisePage('arc-trainer'));
    fake.download.completeError(Exception('offline'));
    await tester.answer();
    expect(find.textContaining('The movement needs internet the first time.', findRichText: true), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('says how far the download is, in bytes that have arrived', (tester) async {
    await tester.show(const ExercisePage(bench), textScale: 2);
    fake.bytes = (got: 1400000, total: 3500000);
    clips.received.value++;
    await tester.pump();
    expect(find.text('Loading the movement, 1.4 of 3.5 MB'), findsOneWidget);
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
        noAlerts: false,
        weightSteps: {},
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
      noAlerts: false,
      weightSteps: {},
    );
    fake.download.complete();
    await tester.show(const ExercisePage(bench));
    expect(fake.asked, contains('$bench female'));
    final mistake = (await tester.core(() => store.exercise(id: bench))).mistakes.first;
    // The same row of buttons as in the workout, good form first and chosen.
    Offset at(String text) => tester.getTopLeft(find.text(text));
    expect(at(mistake.label).dy, at('Good form').dy);
    expect(at(mistake.label).dx, greaterThan(at('Good form').dx));
    bool chosen(String text) => tester.widget<SlantButton>(find.widgetWithText(SlantButton, text)).chosen!;
    expect((chosen('Good form'), chosen(mistake.label)), (true, false));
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
    await tester.hit(find.text('Keep it'));
    expect(await tester.core(() => store.exercises(search: 'my press')), hasLength(1));
    await tester.hit(find.text('Delete exercise'));
    await tester.hit(find.widgetWithText(BigButton, 'Delete'));
    expect(await tester.core(() => store.exercises(search: 'my press')), isEmpty);
    expect(find.text('open'), findsOneWidget);
  });

  /// Bench press done at [grams] for [reps] on [day] of October 2026.
  Future<void> did(int day, int grams, int reps) async {
    final at = DateTime(2026, 10, day, 18).millisecondsSinceEpoch;
    await store.startWorkout(nowMs: at);
    final workout = await store.addExercises(exerciseIds: [bench]);
    final set = workout.exercises.single.sets.first;
    await store.setValues(
      setId: set.id,
      values: Values(weightGrams: grams, reps: reps),
    );
    await store.completeSet(setId: set.id, nowMs: at);
    await store.finishWorkout(name: 'Push', notes: '', endedMs: at + 1000, updateRoutine: false);
  }

  testWidgets('your best, the change and the graph, and the full history one tap away', (tester) async {
    await tester.core(() async {
      await did(1, 22500, 10);
      await did(8, 30000, 6);
      await did(15, 27500, 8);
    });
    await tester.show(ExercisePage(bench, now: () => DateTime(2026, 12, 29)));
    expect(find.text('Your best'), findsOneWidget);
    expect(find.text('30 kg'), findsOneWidget);
    expect(find.text('Heaviest, 6 reps'), findsOneWidget);
    expect(find.text('+5 kg'), findsOneWidget);
    expect(find.text('Since October'), findsOneWidget);
    expect(find.byType(LineGraph), findsOneWidget);
    await tester.hit(find.text('Full history'));
    await tester.scrollUntilVisible(find.text('27.5 kg × 8'), 100, scrollable: find.byType(Scrollable).last);
  });

  testWidgets('one workout has a best and nothing to compare', (tester) async {
    await tester.core(() => did(1, 22500, 10));
    await tester.show(const ExercisePage(bench));
    expect(find.text('22.5 kg'), findsOneWidget);
    expect(find.textContaining('Since'), findsNothing);
    expect(find.byType(LineGraph), findsNothing);
    expect(find.text('Full history'), findsOneWidget);
  });

  testWidgets('an exercise never done says so in one line', (tester) async {
    await tester.show(const ExercisePage(bench));
    expect(find.text('You have not done this exercise yet.'), findsOneWidget);
    expect(find.text('Full history'), findsNothing);
    expect(find.byType(LineGraph), findsNothing);
  });

  testWidgets('your best fits 320 px at 200%', (tester) async {
    await tester.core(() async {
      await did(1, 142500, 10);
      await did(8, 250000, 6);
    });
    await tester.show(const ExercisePage(bench), textScale: 2);
    tester.view.physicalSize = const Size(320, 700);
    await tester.answer();
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Full history'));
    await tester.pump();
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  });

  testWidgets('an unknown exercise says so in plain words', (tester) async {
    await tester.show(const ExercisePage('nothing'));
    expect(find.text('That did not load'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('nothing overflows with text at 200%', (tester) async {
    await tester.show(const ExercisePage(bench), textScale: 2, dark: false);
    fake.download.completeError(Exception('offline'));
    await tester.answer();
    expect(tester.takeException(), isNull);
  });
}
