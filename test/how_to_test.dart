// How to do an exercise, played inside the live workout.
import 'dart:async';

import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/library/player_view.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' as core;
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/live_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'live_support.dart';
import 'support.dart';

const benchName = 'Dumbbell bench press', pulldownName = 'Lat pulldown';

Finder open(String name) => find.bySemanticsLabel('How to do $name');
Finder shut(String name) => find.bySemanticsLabel('Close how to do $name');
Finder _view() => find.byType(PlayerView, skipOffstage: false);
PlayerView _player(WidgetTester tester) => tester.widget<PlayerView>(_view());

extension on WidgetTester {
  Future<void> page({
    Future<int> Function()? routine,
    double textScale = 1,
    bool dark = true,
    bool downloaded = true,
    Size? size,
  }) async {
    if (downloaded) fakeClips.download.complete();
    await runAsync(() async => live.start(await (routine ?? upper)()));
    await show(const LivePage(), textScale: textScale, dark: dark);
    if (size != null) view.physicalSize = size;
    await answer();
    await pump(Settle.time);
  }

  Future<void> hit(Finder finder) async {
    await tap(finder);
    await answer();
    await pump(Settle.time);
  }

  /// Scrolls to [finder], no further than needed, and taps it.
  Future<void> reach(Finder finder) async {
    for (final policy in [
      ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    ]) {
      await Scrollable.ensureVisible(element(finder), alignmentPolicy: policy);
    }
    await pump();
    await hit(finder);
  }

  ScrollPosition get list => state<ScrollableState>(find.byType(Scrollable).first).position;
}

Future<int> _long() => saveRoutine([
  item(bench, List.filled(4, planned(grams: 22500, reps: 10))),
  item(pulldown, List.filled(4, planned(grams: 45000, reps: 12))),
  item('dumbbell-curl', List.filled(4, planned(grams: 10000, reps: 10))),
  item('barbell-squat', List.filled(4, planned(grams: 60000, reps: 8))),
]);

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

  testWidgets('the picture opens the 3D in place and closes it again', (tester) async {
    await tester.page();
    expect(find.text('How to do it'), findsNothing);
    expect(_view(), findsNothing);

    await tester.hit(open(benchName));
    expect(find.byType(LivePage), findsOneWidget);
    expect(find.byType(ExercisePage), findsNothing);
    expect(_player(tester).exercise, bench);
    expect(tester.getSize(_view()).width, 360);
    expect(tester.getSize(_view()).height, 216);
    expect(find.text('Drag to turn'), findsOneWidget);
    expect(open(benchName), findsNothing);
    // The sets below stay usable.
    await tester.reach(find.bySemanticsLabel('$benchName, set 1 not done'));
    expect(live.done, 1);
    // A rest does not close it.
    expect(live.restLeft, isNotNull);
    expect(_view(), findsOneWidget);

    await tester.reach(shut(benchName));
    expect(_view(), findsNothing);
    expect(disposed, hasLength(created.length));
  });

  testWidgets('the line about a first weight stands clear of the picture and of the open demo', (tester) async {
    await tester.page(
      routine: () => saveRoutine([
        item(bench, [planned(reps: 10)]),
      ]),
    );
    final tip = find.textContaining('Pick a weight');
    expect(tester.getRect(tip).top - tester.getRect(open(benchName)).bottom, greaterThanOrEqualTo(8));
    await tester.hit(open(benchName));
    final demo = find.ancestor(of: find.text('Good form'), matching: find.byType(SingleChildScrollView));
    expect(tester.getRect(tip).top - tester.getRect(demo).bottom, greaterThanOrEqualTo(8));
  });

  testWidgets('a muscle is written in sentence case', (tester) async {
    await tester.page(
      routine: () => saveRoutine([
        item('machine-seated-cable-row', [planned(grams: 40000, reps: 10)]),
      ]),
    );
    expect(find.text('Upper back'), findsOneWidget);
    expect(find.text('Upper Back'), findsNothing);
  });

  testWidgets('a mistake is shown in 3D, and Good form returns', (tester) async {
    await tester.page();
    await tester.hit(open(benchName));
    final mistake = (await tester.runAsync(() => store.exercise(id: bench)))!.mistakes.first;
    expect(_player(tester).mistake, isNull);
    await tester.reach(find.text(mistake.label));
    expect(_player(tester).mistake, mistake.id);
    await tester.reach(find.text('Good form'));
    expect(_player(tester).mistake, isNull);
  });

  testWidgets('one is open at a time, and there is one native view', (tester) async {
    await tester.page(routine: _long);
    await tester.hit(open(benchName));
    await tester.scrollUntilVisible(open(pulldownName), 100, scrollable: find.byType(Scrollable).first);
    await tester.pump();
    final before = tester.getTopLeft(open(pulldownName)).dy;
    await tester.hit(open(pulldownName));
    expect(_view(), findsOneWidget);
    expect(_player(tester).exercise, pulldown);
    expect(open(benchName).evaluate().length + shut(benchName).evaluate().length, lessThan(2));
    expect(created.length - disposed.length, 1);
    // The one above closed, and the tapped one did not jump away. It may move up to show its demo.
    expect(tester.getTopLeft(shut(pulldownName)).dy, lessThanOrEqualTo(before + 0.5));
    expect(tester.getTopLeft(shut(pulldownName)).dy, greaterThanOrEqualTo(tester.getTopLeft(find.byType(ListView)).dy));
  });

  testWidgets('opening brings a cut off demo into view and keeps the place', (tester) async {
    await tester.page(routine: _long);
    final list = tester.getRect(find.byType(ListView));
    tester.list.jumpTo(tester.getTopLeft(open(pulldownName)).dy - list.bottom + 100);
    await tester.pump();
    final before = tester.list.pixels;
    await tester.hit(open(pulldownName));
    expect(tester.list.pixels, greaterThan(before));
    expect(tester.getRect(_view()).top, greaterThanOrEqualTo(list.top));
    expect(tester.getRect(_view()).bottom, lessThanOrEqualTo(list.bottom));
    // Only as far as needed.
    expect(tester.getRect(shut(pulldownName)).top, greaterThan(list.top));

    // One that fits does not move the page.
    await tester.hit(shut(pulldownName));
    tester.list.jumpTo(0);
    await tester.pump();
    await tester.hit(open(benchName));
    expect(tester.list.pixels, 0);
  });

  testWidgets('the 3D is let go when scrolled out of the list, and comes back', (tester) async {
    await tester.page(routine: _long);
    await tester.hit(open(benchName));
    final mistake = (await tester.runAsync(() => store.exercise(id: bench)))!.mistakes.first;
    await tester.reach(find.text(mistake.label));
    tester.list.jumpTo(450);
    await tester.pump();
    await tester.pump();
    expect(_view(), findsNothing);
    expect(disposed, hasLength(created.length));
    tester.list.jumpTo(0);
    await tester.answer();
    expect(_player(tester).mistake, mistake.id);
    expect(created.length - disposed.length, 1);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(disposed, hasLength(created.length));
  });

  testWidgets('dragging on the model turns it, dragging elsewhere scrolls', (tester) async {
    await tester.page(routine: _long);
    await tester.hit(open(benchName));
    await tester.drag(_view(), const Offset(0, -100), warnIfMissed: false);
    await tester.pump();
    expect(tester.list.pixels, 0);
    await tester.drag(find.text('Drag to turn'), const Offset(0, -100));
    await tester.pump();
    expect(tester.list.pixels, greaterThan(0));
  });

  testWidgets('shows the download, offline and Try again in the same place', (tester) async {
    await tester.page(downloaded: false);
    await tester.hit(open(benchName));
    expect(find.text('Downloading 3D'), findsOneWidget);
    expect(_view(), findsNothing);
    fakeClips.download.completeError(Exception('offline'));
    await tester.answer();
    expect(find.textContaining('could not be downloaded'), findsOneWidget);
    fakeClips.reset();
    fakeClips.download.complete();
    await tester.reach(find.text('Try again'));
    expect(_view(), findsOneWidget);
  });

  testWidgets('without a clip there is no play mark, and the picture opens the exercise page', (tester) async {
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
    expect(find.byIcon(Icons.play_arrow), findsNothing);
    await tester.hit(open('My press'));
    expect(find.byType(ExercisePage), findsOneWidget);
    expect(_view(), findsNothing);
  });

  testWidgets('More opens the exercise page, and closes the demo first', (tester) async {
    await tester.page();
    await tester.hit(open(benchName));
    await tester.reach(find.byTooltip('More, $benchName'));
    await tester.reach(find.text('Exercise details'));
    expect(find.byType(ExercisePage), findsOneWidget);
    // The page's own is the only one.
    expect(created.length - disposed.length, 1);
    await tester.hit(find.byTooltip('Back'));
    expect(_view(), findsNothing);
    expect(open(benchName), findsOneWidget);
  });

  for (final (dark, scale) in [(true, 1.0), (false, 2.0), (false, 1.0), (true, 2.0)]) {
    testWidgets('fits 320 px at ${scale}x with labelled 48 px targets (dark: $dark)', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.page(textScale: scale, dark: dark, size: const Size(320, 700));
      await tester.reach(open(benchName));
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await tester.reach(find.bySemanticsLabel('$benchName, set 1 not done'));
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      semantics.dispose();
    });
  }

  testWidgets('a page laid over the workout closes its demo', (tester) async {
    await tester.page();
    await tester.hit(open(benchName));
    expect(_view(), findsOneWidget);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold())));
    await tester.pump(Settle.time);
    await tester.pump(Settle.time);
    expect(_view(), findsNothing);
    navigator.pop();
    for (var frame = 0; frame < 4; frame++) {
      await tester.pump(Settle.time);
    }
    expect(open(benchName), findsOneWidget);
    expect(_view(), findsNothing);
  });
}
