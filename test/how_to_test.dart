// How to do an exercise, inside the live workout: the "How to" sheet, and the first three times.
import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/library/model_view.dart';
import 'package:flutter/rendering.dart' show BoxDecoration;
import 'package:flutter/widgets.dart' show DecoratedBox;
import 'package:fit_app/library/player_view.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' as core;
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/live_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show Visibility;
import 'package:flutter_test/flutter_test.dart';

import 'library_support.dart' show playerSays;
import 'live_support.dart';
import 'live_ui.dart';
import 'support.dart';

Finder _view() => find.byType(PlayerView, skipOffstage: false);
PlayerView _player(WidgetTester tester) => tester.widget<PlayerView>(_view());

extension on WidgetTester {
  Future<void> page({
    Future<int> Function()? routine,
    double textScale = 1,
    bool dark = true,
    bool downloaded = true,
    Size size = const Size(360, 780),
  }) async {
    if (downloaded) fakeClips.download.complete();
    await open(routine: routine, textScale: textScale, dark: dark, size: size);
  }

  Future<void> howTo() => hit(find.text('How to do it'));

  Future<void> close() async {
    await tapAt(const Offset(20, 8));
    await answer();
    await pump(const Duration(seconds: 1));
  }
}

/// Bench press three times before, so it is no longer new.
Future<int> _known() async {
  final routine = await upper(rest: 0);
  for (var i = 0; i < 3; i++) {
    final workout = await store.startWorkout(routineId: routine, nowMs: i * 1000);
    await store.completeSet(setId: workout.exercises.first.sets.first.id, nowMs: i * 1000);
    await store.finishWorkout(name: 'Upper', notes: '', endedMs: i * 1000 + 1, updateRoutine: false);
  }
  return routine;
}

void main() {
  useLiveModel();
  final created = <int>[], disposed = <int>[];
  setUp(() {
    created.clear();
    disposed.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform_views,
      (call) async {
        if (call.method == 'create') created.add((call.arguments as Map)['id'] as int);
        if (call.method == 'dispose') disposed.add((call.arguments as Map)['id'] as int);
        return call.method == 'create' ? 1 : null;
      },
    );
  });

  testWidgets('the set page shows the picture and how to do it', (tester) async {
    await tester.page();
    expect(find.bySemanticsLabel('Picture of Dumbbell bench press, play again'), findsOneWidget);
    expect(find.textContaining('Sit with the dumbbells'), findsOneWidget);
    expect(_view(), findsNothing);
  });

  testWidgets('they stay after three times, and "How to" has the 3D', (tester) async {
    await tester.page(routine: _known);
    expect(find.bySemanticsLabel(RegExp('^Picture of')), findsOneWidget);
    expect(find.textContaining('Sit with the dumbbells'), findsOneWidget);
    await tester.howTo();
    expect(find.textContaining('Sit with the dumbbells'), findsNWidgets(2), reason: 'on the sheet too');
    expect(_player(tester).exercise, bench);
    // Its room is kept while there is nothing to turn, so only whether it shows is asked.
    bool shows() => tester
        .widget<Visibility>(find.ancestor(of: find.text('Drag to turn'), matching: find.byType(Visibility)).first)
        .visible;
    expect(shows(), isFalse);
    await playerSays(tester, created.last, 'ready');
    expect(shows(), isTrue);
    expect(created.length - disposed.length, 1);

    await tester.close();
    expect(_view(), findsNothing);
    expect(disposed, hasLength(created.length));
    await tester.hit(done());
    expect(live.done, 1);
  });

  testWidgets('the picture moves by its own count, and a screen reader can play it again', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.page();
    ExerciseImage picture() => tester.widget<ExerciseImage>(find.byType(ExerciseImage));
    expect(picture().moving, isTrue);
    await tester.pump(const Duration(seconds: 20));
    expect(picture().moving, isTrue, reason: 'no timer takes the movement away: a tap on it plays it again');
    final before = tester.state(find.descendant(of: find.byType(ExerciseImage), matching: find.byType(OnScreen)));
    tester.semantics.tap(find.semantics.byLabel('Picture of Dumbbell bench press, play again'));
    await tester.pump();
    expect(
      tester.state(find.descendant(of: find.byType(ExerciseImage), matching: find.byType(OnScreen))),
      isNot(before),
    );
    semantics.dispose();
  });

  testWidgets('a mistake is shown in 3D, and Good form returns', (tester) async {
    await tester.page();
    await tester.howTo();
    final mistake = (await tester.runAsync(() => store.exercise(id: bench)))!.mistakes.first;
    expect(_player(tester).mistake, isNull);
    // Under the figure nothing is laid over it until it is shown close up.
    Finder fades() => find.descendant(
      of: find.byType(ModelView),
      matching: find.byWidgetPredicate(
        (w) => w is DecoratedBox && w.decoration is BoxDecoration && (w.decoration as BoxDecoration).gradient != null,
      ),
    );
    expect(fades(), findsNothing);
    await tester.hit(find.text(mistake.label));
    expect(_player(tester).mistake, mistake.id);
    expect(fades(), findsNWidgets(2), reason: 'top and bottom');
    await tester.hit(find.text('The right way'));
    expect(_player(tester).mistake, isNull);
  });

  testWidgets('dragging on the model turns it and leaves the sheet open', (tester) async {
    await tester.page();
    await tester.howTo();
    final before = tester.getTopLeft(_view());
    await tester.drag(_view(), const Offset(0, 200), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(_view()), before);
  });

  testWidgets('shows the download, offline and Try again in the same place', (tester) async {
    await tester.page(downloaded: false);
    await tester.howTo();
    expect(find.text('Loading the movement'), findsOneWidget);
    expect(_view(), findsNothing);
    fakeClips.download.completeError(Exception('offline'));
    await tester.answer();
    expect(find.textContaining('internet', findRichText: true), findsOneWidget);
    fakeClips.reset();
    fakeClips.download.complete();
    await tester.hit(find.text('Try again'));
    expect(_view(), findsOneWidget);
  });

  testWidgets('without a clip there is the picture, and the way to the exercise page', (tester) async {
    await tester.page(
      routine: () async {
        final mine = await store.createExercise(
          new_: const core.NewExercise(name: 'My press', kind: core.Kind.weightReps, muscle: 'Chest'),
        );
        return saveRoutine([
          item(mine.id, [planned(grams: 10000, reps: 8)]),
        ]);
      },
    );
    await tester.howTo();
    expect(_view(), findsNothing);
    await tester.hit(find.text('More about it'));
    expect(find.byType(ExercisePage), findsOneWidget);
  });

  testWidgets('"More about it" opens the exercise page with one native view', (tester) async {
    await tester.page();
    await tester.howTo();
    await tester.hit(find.text('More about it'));
    expect(find.byType(ExercisePage), findsOneWidget);
    // The exercise has none of its own, and its movement page the only one.
    expect(created.length - disposed.length, 0);
    await tester.hit(find.text('Watch the movement'));
    expect(created.length - disposed.length, 1);
    await tester.hit(find.byTooltip('Back'));
    await tester.hit(find.byTooltip('Back'));
    expect(_view(), findsNothing);
    expect(find.byType(LivePage), findsOneWidget);
  });

  for (final (dark, scale) in [(true, 1.0), (false, 2.0), (false, 1.0), (true, 2.0)]) {
    testWidgets('fits 320 px at ${scale}x with labelled 48 px targets (dark: $dark)', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.page(textScale: scale, dark: dark, size: const Size(320, 700));
      expect(tester.takeException(), isNull);
      await tester.howTo();
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
    });
  }
}
