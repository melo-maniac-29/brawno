import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/sheet.dart';
import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/library/player_view.dart';
import 'package:fit_app/progress/graph.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Theme;

import '../library_support.dart';
import '../support.dart';

void main() {
  useRealStore();
  final fake = useFakeClips();

  Future<Exercise> custom(WidgetTester tester, {String? clip}) => tester.core(
    () => store.createExercise(
      new_: NewExercise(name: 'My press', kind: Kind.weightReps, muscle: 'Chest', clipId: clip),
    ),
  );

  /// The page of the 3D figure, as "Watch the movement" opens it.
  Future<void> watch(WidgetTester tester, String id, {double textScale = 1, bool dark = true}) async {
    final exercise = await tester.core(() => store.exercise(id: id));
    await tester.show(MovementPage(exercise), textScale: textScale, dark: dark);
  }

  testWidgets('the figure is behind "Watch the movement", and a mistake opens it there', (tester) async {
    fake.download.complete();
    final mistake = (await tester.core(() => store.exercise(id: bench))).mistakes.first;
    await tester.show(const ExercisePage(bench));
    expect(find.byType(PlayerView), findsNothing);
    expect(fake.asked, isEmpty);
    await tester.hit(find.text('Watch the movement'));
    expect(tester.widget<PlayerView>(find.byType(PlayerView)).mistake, isNull);
    await tester.hit(find.byTooltip('Back'));
    await tester.hit(find.text(mistake.label));
    expect(tester.widget<PlayerView>(find.byType(PlayerView)).mistake, mistake.id);
  });

  testWidgets('shows the download, its failure and Try again', (tester) async {
    await watch(tester, bench);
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
    await watch(tester, bench, textScale: 2);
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
    expect(
      tester.getTopLeft(hint()).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(find.byType(PlayerView)).dy),
      reason: 'under the figure, not over a tall machine',
    );
    await tester.ensureVisible(find.byType(PlayerView));
    await tester.pump();
    await tester.drag(find.byType(PlayerView), const Offset(60, 0));
    await tester.pump();
    expect(hint(), findsNothing, reason: 'gone once it has been turned');
    await playerSays(tester, id, 'error');
    expect(hint(), findsNothing, reason: 'this phone cannot show it');
  });

  testWidgets('without a moving picture, says the movement needs the internet', (tester) async {
    await watch(tester, 'arc-trainer');
    fake.download.completeError(Exception('offline'));
    await tester.answer();
    expect(find.textContaining('You need internet the first time.', findRichText: true), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('says how far the download is, in bytes that have arrived', (tester) async {
    await watch(tester, bench, textScale: 2);
    fake.bytes = (got: 1400000, total: 3500000);
    clips.received.value++;
    await tester.pump();
    expect(find.text('Loading, 1.4 of 3.5 MB'), findsOneWidget);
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
    await watch(tester, bench);
    expect(fake.asked, contains('$bench female'));
    final mistake = (await tester.core(() => store.exercise(id: bench))).mistakes.first;
    // Rows under one heading, the right way first and shown.
    expect(find.text('Often done wrong'), findsOneWidget);
    Offset at(String text) => tester.getTopLeft(find.text(text));
    expect(at(mistake.label).dy, greaterThan(at('The right way').dy));
    expect(at(mistake.label).dx, at('The right way').dx);
    bool shown(String text) => find
        .descendant(of: find.widgetWithText(SheetRow, text), matching: find.byType(ChosenMark))
        .evaluate()
        .isNotEmpty;
    expect((shown('The right way'), shown(mistake.label)), (true, false));
    await tester.hit(find.text(mistake.label));
    expect(tester.widget<PlayerView>(find.byType(PlayerView)).mistake, mistake.id);
    expect((shown('The right way'), shown(mistake.label)), (false, true));
    await tester.hit(find.text('The right way'));
    expect(tester.widget<PlayerView>(find.byType(PlayerView)).mistake, isNull);
  });

  testWidgets('a mistake chosen below brings the figure back into sight', (tester) async {
    fake.download.complete();
    final mistake = (await tester.core(() => store.exercise(id: bench))).mistakes.last;
    await watch(tester, bench);
    tester.view.physicalSize = const Size(360, 480);
    await tester.answer();
    await tester.dragFrom(const Offset(180, 450), const Offset(0, -600));
    await tester.answer();
    expect(tester.getTopLeft(find.byType(PlayerView)).dy, lessThan(0));
    await tester.hit(find.text(mistake.label));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.getTopLeft(find.byType(PlayerView)).dy, greaterThanOrEqualTo(0));
  });

  testWidgets('a custom exercise borrows the movement and its mistakes', (tester) async {
    fake.download.complete();
    final mine = await custom(tester, clip: bench);
    await tester.show(ExercisePage(mine.id));
    final mistake = (await tester.core(() => store.exercise(id: bench))).mistakes.first;
    expect(find.text(mistake.label), findsOneWidget);
    await tester.hit(find.text('Watch the movement'));
    expect(fake.asked, contains('$bench male'));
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
    expect(find.text('Works the chest.'), findsOneWidget);
    expect(find.text('Often done wrong'), findsNothing);

    await tester.hit(find.text('Delete this exercise'));
    expect(find.text('Delete My press?'), findsOneWidget);
    await tester.hit(find.text('Keep it'));
    expect(await tester.core(() => store.exercises(search: 'my press')), hasLength(1));
    await tester.hit(find.text('Delete this exercise'));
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

  testWidgets('your best, how far it has come, and all your times one tap away', (tester) async {
    await tester.core(() async {
      await did(1, 22500, 10);
      await did(8, 30000, 6);
      await did(15, 27500, 8);
    });
    await tester.show(ExercisePage(bench, now: () => DateTime(2026, 12, 29)));
    expect(find.text('Your best'), findsOneWidget);
    expect(find.text('30 kg'), findsOneWidget);
    expect(find.text('6 times, on 8 October'), findsOneWidget);
    // The last time was lighter than the first weeks: nothing is compared.
    expect(find.textContaining('30 kg on'), findsNothing);
    // The last times and their curve are on the page; every time is one tap away.
    expect(find.text('Last times'), findsOneWidget);
    expect(find.byType(LineGraph), findsOneWidget);
    await tester.hit(find.text('All your times'));
    await tester.scrollUntilVisible(find.text('27.5 kg: 8'), 100, scrollable: find.byType(Scrollable).last);
  });

  testWidgets('one workout has a best and nothing to compare', (tester) async {
    await tester.core(() => did(1, 22500, 10));
    await tester.show(const ExercisePage(bench));
    expect(find.text('22.5 kg'), findsOneWidget);
    expect(find.textContaining('than in'), findsNothing);
    expect(find.text('All your times'), findsOneWidget);
  });

  testWidgets('an exercise never done says nothing about it', (tester) async {
    await tester.show(const ExercisePage(bench));
    expect(find.textContaining('not done'), findsNothing);
    expect(find.text('Your best'), findsNothing);
    expect(find.text('All your times'), findsNothing);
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
    await tester.ensureVisible(find.text('All your times'));
    await tester.pump();
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  });

  testWidgets('an unknown exercise says so in plain words', (tester) async {
    await tester.show(const ExercisePage('nothing'));
    expect(find.text('That did not load'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('the longest mistake of the bench press fits its row at 320 px and 200%', (tester) async {
    fake.download.complete();
    await tester.show(const ExercisePage('barbell-bench-press'), textScale: 2);
    tester.view.physicalSize = const Size(320, 568);
    await tester.answer();
    await tester.ensureVisible(find.text('Elbows point out to the sides'));
    await tester.pump();
    final words = tester.getRect(find.text('Elbows point out to the sides'));
    expect((words.left >= 24, words.right <= 320 - 24, tester.takeException()), (true, true, null));
  });

  testWidgets('nothing overflows with text at 200%', (tester) async {
    await tester.show(const ExercisePage(bench), textScale: 2, dark: false);
    expect(tester.takeException(), isNull);
    await watch(tester, bench, textScale: 2, dark: false);
    fake.download.completeError(Exception('offline'));
    await tester.answer();
    expect(tester.takeException(), isNull);
  });
}
