// The You tab: one number, what got stronger, the month, then three rows.
import 'package:fit_app/app.dart';
import 'package:fit_app/progress/body_weight_page.dart';
import 'package:fit_app/progress/history_page.dart';
import 'package:fit_app/progress/muscles_page.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' as core;
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/week/week.dart';
import 'package:fit_app/you/settings_page.dart';
import 'package:fit_app/you/workouts_page.dart';
import 'package:fit_app/you/you_tab.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'library_support.dart' show useFakeClips;
import 'progress_data.dart';
import 'support.dart';
import 'you_data.dart';

void main() {
  useRealStore();
  useFakeClips();
  final initial = settings.value;
  setUp(() => settings.value = initial);

  // A Tuesday, in the week of Monday 28 December.
  final now = DateTime(2026, 12, 29, 9);
  Widget you() => Scaffold(
    body: SafeArea(child: YouTab(now: () => now)),
  );

  Future<void> down(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(finder, 150, scrollable: find.byType(Scrollable).first);
    await tester.answer();
  }

  Finder said(Pattern label) => find.bySemanticsLabel(label);

  core.PlannedSet planned() => const core.PlannedSet(
    setType: core.SetType.normal,
    target: core.Values(weightGrams: 20000, reps: 10, durationS: 30),
    restS: 90,
  );
  core.RoutineExercise part(core.Section section, String exercise) => core.RoutineExercise(
    section: section,
    exerciseId: exercise,
    notes: '',
    sets: [planned()],
    alternatives: const [],
  );

  /// Finishes a workout of these parts, with only the sets of the parts in [did] done.
  Future<void> parts(DateTime at, List<core.RoutineExercise> of, {required Set<core.Section> did}) async {
    final routine = await store.saveRoutine(
      routine: core.Routine(id: 0, name: 'Parts', exercises: of),
    );
    final workout = await store.startWorkout(routineId: routine, nowMs: at.millisecondsSinceEpoch);
    for (final row in workout.exercises) {
      if (did.contains(row.section)) {
        await store.completeSet(setId: row.sets.first.id, nowMs: at.millisecondsSinceEpoch);
      }
    }
    await store.finishWorkout(
      name: 'Parts',
      notes: '',
      endedMs: at.millisecondsSinceEpoch + 60000,
      updateRoutine: false,
    );
  }

  /// A week of bench press on Monday and squats on Thursday, in use.
  Future<void> week() async {
    core.Routine routine(String name, String exercise) =>
        core.Routine(id: 0, name: name, exercises: [part(core.Section.workout, exercise)]);
    await store.usePlanWeek(
      name: 'Mine',
      routines: [routine('Push', 'dumbbell-bench-press'), routine('Legs', 'barbell-squat')],
      days: [0, null, null, 1, null, null, null],
      week: weekDates(DateTime(2026, 12, 28)),
      todayDate: '2026-12-28',
    );
  }

  testWidgets('before the first workout there is nothing yet, no calendar and no zero', (tester) async {
    await tester.show(you());
    expect(find.text('You'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Nothing yet'), findsOneWidget);
    expect(find.text('Do your first workout and you see here how it goes.'), findsOneWidget);
    expect(find.text('December'), findsNothing);
    expect(find.textContaining('0'), findsNothing);
    expect(find.text('All workouts'), findsNothing);
    // The weight can be written down from the start.
    await tester.tapAndAnswer(find.text('Body weight'));
    expect(find.byType(BodyWeightPage), findsOneWidget);
  });

  testWidgets('weeks in a row is the big number, and with one week the workouts of the month', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.core(() => lifted(DateTime(2026, 12, 28, 18)));
    await tester.show(you());
    expect(said('1 workout this month'), findsOneWidget);
    expect(find.textContaining('in a row'), findsNothing);

    await tester.core(() async {
      for (final day in [21, 14, 7]) {
        await lifted(DateTime(2026, 12, day, 18));
      }
    });
    await tester.show(const SizedBox());
    await tester.show(you());
    expect(said('4 weeks in a row with a workout'), findsOneWidget);
    // Read as it stands: the title, the number, then Settings.
    final read = [for (final node in tester.semantics.simulatedAccessibilityTraversal()) node.label];
    int at(String label) => read.indexWhere((said) => said.startsWith(label));
    expect(at('You'), lessThan(at('4 weeks in a row')));
    expect(at('4 weeks in a row'), lessThan(at('Settings')));
    handle.dispose();
  });

  testWidgets('a broken run shows the workouts of the month, or no number at all', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.core(() => lifted(DateTime(2026, 8, 3, 18)));
    await tester.show(you());
    expect(said(RegExp('this month|in a row')), findsNothing);
    expect(find.textContaining(RegExp(r'^0\b')), findsNothing);
    expect(find.text('What you do most'), findsNothing, reason: 'nothing in the last 3 months');

    await tester.core(() async {
      await lifted(DateTime(2026, 12, 1, 18));
      await lifted(DateTime(2026, 12, 2, 18));
    });
    await tester.show(const SizedBox());
    await tester.show(you());
    expect(said('2 workouts this month'), findsOneWidget);
    expect(said(RegExp('in a row')), findsNothing);
    handle.dispose();
  });

  testWidgets('a warm-up alone does not count, stretches alone do', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.core(() async {
      await parts(
        DateTime(2026, 12, 1, 18),
        [part(core.Section.warmUp, bench), part(core.Section.workout, 'lat-pulldown')],
        did: {core.Section.warmUp},
      );
      await parts(DateTime(2026, 12, 2, 18), [part(core.Section.stretch, bench)], did: {core.Section.stretch});
    });
    await tester.show(you());
    expect(said('1 workout this month'), findsOneWidget);
    expect(said('Wednesday 2 December, Parts'), findsOneWidget);
    // The calendar has every workout; only the numbers leave a warm-up out.
    expect(said('Tuesday 1 December, Parts'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('getting stronger has the weight now and the gain, and opens the exercise over time', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.core(() async {
      await lifted(DateTime(2026, 10, 3), grams: 17500);
      await lifted(DateTime(2026, 12, 28, 18), grams: 22500);
      // One that did not grow is not called stronger.
      await lifted(DateTime(2026, 11, 1), exercise: 'lat-pulldown', grams: 40000);
      await lifted(DateTime(2026, 12, 1), exercise: 'lat-pulldown', grams: 40000);
    });
    await tester.show(you());
    expect(find.text('Getting stronger'), findsOneWidget);
    expect(find.text('22.5 kg now, since October'), findsOneWidget);
    expect(find.text('+5 kg'), findsOneWidget);
    expect(find.text('Lat pulldown'), findsNothing);
    final row = said('Dumbbell bench press, 5 kilograms more, 22.5 kilograms now, since October');
    expect(row, findsOneWidget);
    await tester.tapAndAnswer(find.text('+5 kg'));
    expect(find.byType(ExerciseHistoryPage), findsOneWidget);
    handle.dispose();
  });

  testWidgets('nothing heavier is what you do most, with the weight of now', (tester) async {
    await tester.core(() async {
      await lifted(DateTime(2026, 10, 3), grams: 22500);
      await lifted(DateTime(2026, 12, 28, 18), grams: 20000);
    });
    await tester.show(you());
    expect(find.text('What you do most'), findsOneWidget);
    expect(find.text('Getting stronger'), findsNothing);
    expect(find.text('since October'), findsOneWidget);
    expect(find.text('20 kg'), findsOneWidget);
    expect(find.textContaining('−'), findsNothing);
  });

  testWidgets('less help is better and is said so', (tester) async {
    await tester.core(() async {
      await lifted(DateTime(2026, 10, 3), exercise: 'machine-assisted-pull-up', grams: 30000);
      await lifted(DateTime(2026, 12, 28, 18), exercise: 'machine-assisted-pull-up', grams: 20000);
    });
    await tester.show(you());
    expect(find.text('Getting stronger'), findsOneWidget);
    expect(find.text('10 kg less help'), findsOneWidget);
    expect(find.text('20 kg help now, since October'), findsOneWidget);
  });

  testWidgets('a lift done once says the weight and the reps', (tester) async {
    await tester.core(() => lifted(DateTime(2026, 12, 29, 7), grams: 40823, reps: 10));
    await tester.core(() => changeSettings(settings.value.change(pounds: true)));
    await tester.show(you());
    expect(find.text('10 times, today'), findsOneWidget);
    expect(find.text('90 lb'), findsOneWidget);
    expect(find.textContaining('once'), findsNothing);
  });

  testWidgets('three rows say the most important thing and open', (tester) async {
    await tester.core(week);
    await tester.core(() => lifted(DateTime(2026, 12, 28, 18)));
    await tester.core(() => store.addBodyWeight(grams: 81500, atMs: DateTime(2026, 12, 1).millisecondsSinceEpoch));
    await tester.show(you());
    tester.view.physicalSize = const Size(360, 2400);
    await tester.answer();
    expect(find.text('The last one: Upper, yesterday'), findsOneWidget);
    expect(find.text('Legs are low so far. Thursday is Legs'), findsOneWidget);
    expect(find.text('81.5 kg, on 1 December'), findsOneWidget);
    for (final (row, page) in [
      ('All workouts', WorkoutsPage),
      ('Muscles this week', MusclesPage),
      ('Body weight', BodyWeightPage),
    ]) {
      await tester.tapAndAnswer(find.widgetWithText(ValueRow, row));
      expect(find.byType(page), findsOneWidget);
      await tester.tapAndAnswer(find.byTooltip('Back'));
    }
    await tester.tapAndAnswer(find.text('Settings'));
    expect(find.byType(SettingsPage), findsOneWidget);
  });

  testWidgets('the rows say so where there is nothing', (tester) async {
    await tester.core(() => lifted(DateTime(2026, 12, 1, 18)));
    await tester.show(you());
    tester.view.physicalSize = const Size(360, 2400);
    await tester.answer();
    expect(find.text('Nothing yet since Monday'), findsOneWidget);
    expect(find.text('Not written down yet'), findsOneWidget);
  });

  testWidgets('with less motion the number is there at once', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.core(() => lifted(DateTime(2026, 12, 28, 18)));
    await tester.show(you());
    expect(tester.widget<Rise>(find.byType(Rise)).duration, Duration.zero);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('years of training fit 320 x 568 at 200% in both themes', (tester) async {
    await tester.core(() async {
      await week();
      for (var i = 0; i < 160; i++) {
        final day = DateTime(2026, 12, 28, 18).subtract(Duration(days: i * 7));
        await lifted(DateTime(day.year, day.month, day.day, 18), grams: 142500 - i * 500);
      }
      await store.addBodyWeight(grams: 81500, atMs: DateTime(2026, 12, 1).millisecondsSinceEpoch);
    });
    final handle = tester.ensureSemantics();
    for (final dark in [true, false]) {
      await tester.show(you(), textScale: 2, dark: dark);
      tester.view.physicalSize = const Size(320, 568);
      await tester.answer();
      expect(said('160 weeks in a row with a workout'), findsOneWidget);
      for (var i = 0; i < 10; i++) {
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        expect(tester.takeException(), isNull);
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -350));
        await tester.pump();
        await tester.answer();
      }
      await down(tester, find.text('Body weight'));
      await tester.show(const SizedBox());
    }
    handle.dispose();
  });
}
