import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/live_page.dart';
import 'package:fit_app/workout/set_dock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'live_support.dart';
import 'support.dart';

extension on WidgetTester {
  Future<void> hit(Finder finder) async {
    await ensureVisible(finder);
    await pump();
    await tap(finder);
    await answer();
    await pump(const Duration(seconds: 1));
  }

  /// Starts from a routine, does [done] bench sets and opens the finish page.
  Future<void> finishAfter(int done, {double textScale = 1, Future<void> Function()? change}) async {
    await runAsync(() async {
      await live.start(await upper());
      for (var i = 0; i < done; i++) {
        await live.complete(live.benchSets[i].id);
      }
      await live.skipRest();
      await change?.call();
    });
    clock += 52 * 60000;
    await show(const LivePage(), textScale: textScale);
    await pump(Settle.time);
    await hit(find.text('Finish'));
  }
}

void main() {
  useLiveModel();

  testWidgets('says what was done and what was not, and saves', (tester) async {
    await tester.finishAfter(2);
    // A giant number with its words beside it, read out as one sentence.
    expect(find.bySemanticsLabel('2 sets in 52 min.'), findsOneWidget);
    expect(find.text('2 sets are not done'), findsOneWidget);
    expect(find.text('2 × 22.5 kg'), findsOneWidget);
    expect(find.text('Not done'), findsOneWidget);
    expect(find.text('Update the routine?'), findsNothing);

    await tester.hit(find.text('Go back'));
    expect(find.text('Set 3 of 3'), findsOneWidget);
    await tester.hit(find.text('Finish'));
    await tester.enterText(
      find.descendant(of: find.widgetWithText(Labelled, 'Name'), matching: find.byType(TextField)),
      'Chest day',
    );
    await tester.hit(find.text('Add a note'));
    await tester.enterText(
      find.descendant(of: find.widgetWithText(Labelled, 'Note'), matching: find.byType(TextField)),
      'Felt good',
    );
    // The cursor handle of the note hangs over the button until the keyboard is closed.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(seconds: 1));
    await tester.hit(find.text('Save workout'));

    expect(live.workout, null);
    await tester.runAsync(() async {
      final saved = (await store.workouts(limit: 10)).single;
      expect(saved.name, 'Chest day');
      expect(saved.sets, 2);
      expect(saved.endedMs, clock);
      expect((await store.workout(id: saved.id)).notes, 'Felt good');
    });
  });

  testWidgets('asks about the routine only when it changed, and updates it when told to', (tester) async {
    await tester.finishAfter(1, change: () => live.addExercises(['dumbbell-curl']));
    expect(find.text('Update the routine?'), findsOneWidget);
    await tester.hit(find.byType(SlantSwitch));
    await tester.hit(find.text('Save workout'));
    await tester.runAsync(() async => expect((await store.routines()).single.exercises, hasLength(3)));
  });

  testWidgets('leaves the routine alone unless told', (tester) async {
    await tester.finishAfter(1, change: () => live.addExercises(['dumbbell-curl']));
    await tester.hit(find.text('Save workout'));
    await tester.runAsync(() async => expect((await store.routines()).single.exercises, hasLength(2)));
  });

  testWidgets('Discard asks first', (tester) async {
    await tester.finishAfter(1);
    await tester.hit(find.text('Discard'));
    expect(find.text('Discard this workout?'), findsOneWidget);
    await tester.hit(find.text('Keep it'));
    expect(live.workout, isNotNull);
    await tester.hit(find.text('Discard'));
    await tester.hit(find.widgetWithText(TextButton, 'Discard').last);
    expect(live.workout, null);
    await tester.runAsync(() async => expect(await store.workouts(limit: 10), isEmpty));
  });

  testWidgets('with no sets done there is only Discard and Go back', (tester) async {
    await tester.finishAfter(0);
    expect(find.text('No sets are done yet.'), findsOneWidget);
    expect(find.text('Save workout'), findsNothing);
    expect(find.text('Discard'), findsOneWidget);
    await tester.hit(find.text('Go back'));
    expect(find.text('Set 1 of 3'), findsOneWidget);
  });

  testWidgets('nothing overflows at 200% text, with the routine question', (tester) async {
    await tester.finishAfter(1, textScale: 2, change: () => live.addExercises(['dumbbell-curl']));
    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.text('Save workout')).bottom, lessThanOrEqualTo(780));
    await tester.drag(find.byType(SingleChildScrollView).last, const Offset(0, -800));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });
}
