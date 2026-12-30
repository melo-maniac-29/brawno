// The You tab: weeks in a row, sets for each muscle, getting stronger, then the month and the rest.
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' show Section;
import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' as core;
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/you/calendar_day.dart';
import 'package:fit_app/you/settings_page.dart';
import 'package:fit_app/you/workouts_page.dart';
import 'package:fit_app/you/you_tab.dart';
import 'package:fit_app/week/week.dart';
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

  Finder said(String label) => find.bySemanticsLabel(label);

  /// A week of bench press on Monday and squats on Thursday, three sets each, in use.
  Future<void> week() async {
    core.PlannedSet set() => const core.PlannedSet(
      setType: core.SetType.normal,
      target: core.Values(weightGrams: 20000, reps: 10),
      restS: 90,
    );
    core.Routine routine(String name, String exercise) => core.Routine(
      id: 0,
      name: name,
      exercises: [
        core.RoutineExercise(
          section: Section.workout,
          exerciseId: exercise,
          notes: '',
          sets: [set(), set(), set()],
          alternatives: const [],
        ),
      ],
    );
    await store.usePlanWeek(
      name: 'Mine',
      routines: [routine('Push', 'dumbbell-bench-press'), routine('Legs', 'barbell-squat')],
      days: [0, null, null, 1, null, null, null],
      week: weekDates(DateTime(2026, 12, 28)),
      todayDate: '2026-12-28',
    );
  }

  testWidgets('a new person is told where things will show up, without a big zero', (tester) async {
    await tester.show(you());
    expect(find.text('You'), findsOneWidget);
    expect(find.text('Finish a workout and it shows up here.'), findsOneWidget);
    expect(find.textContaining('in a row'), findsNothing);
    expect(find.textContaining('Sets for each muscle'), findsNothing);
    expect(find.text('Getting stronger'), findsNothing);
    await down(tester, find.text('Not logged yet'));
    expect(find.text('All workouts'), findsNothing);
  });

  testWidgets('weeks in a row is the big number, one week said as one', (tester) async {
    await tester.core(() => lifted(DateTime(2026, 12, 28, 18)));
    await tester.show(you());
    expect(find.text('1 week'), findsOneWidget);
    expect(find.text('of training in a row'), findsOneWidget);

    await tester.core(() async {
      for (final day in [21, 14, 7]) {
        await lifted(DateTime(2026, 12, day, 18));
      }
    });
    await tester.show(const SizedBox());
    await tester.show(you());
    expect(find.text('4 weeks'), findsOneWidget);
  });

  testWidgets('a broken run is one friendly line, not a zero', (tester) async {
    await tester.core(() => lifted(DateTime(2026, 11, 2, 18)));
    await tester.show(you());
    expect(find.text('Finish a workout this week to start a new run.'), findsOneWidget);
    expect(find.textContaining('0 weeks'), findsNothing);
  });

  testWidgets('sets are grouped as people say it, with the muscles one tap away', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.core(() async {
      await lifted(DateTime(2026, 12, 28, 18), exercise: 'lat-pulldown');
      await lifted(DateTime(2026, 12, 28, 19), exercise: 'machine-seated-cable-row');
    });
    await tester.show(you());
    for (final label in ['Chest, 0 sets', 'Back, 2 sets', 'Legs, 0 sets', 'Arms, 0 sets', 'Core, 0 sets']) {
      await down(tester, said(label));
    }
    expect(said('Sides of the back, 1 set'), findsNothing);
    await tester.ensureVisible(said('Back, 2 sets'));
    await tester.pump();
    await tester.tap(said('Back, 2 sets'));
    await tester.pump();
    expect(said('Sides of the back, 1 set'), findsOneWidget);
    expect(said('Upper back, 1 set'), findsOneWidget);
    await tester.tap(said('Back, 2 sets'));
    await tester.pump();
    expect(said('Sides of the back, 1 set'), findsNothing);
    handle.dispose();
  });

  testWidgets('what is low is said only with a week in use', (tester) async {
    await tester.core(() => lifted(DateTime(2026, 12, 28, 18)));
    await tester.show(you());
    expect(find.textContaining('low so far'), findsNothing);

    await tester.core(week);
    await tester.show(const SizedBox());
    await tester.show(you());
    await down(tester, find.text('Legs are low so far. Thursday is Legs.'));
  });

  testWidgets('getting stronger has the weight and the gain, and opens the exercise', (tester) async {
    await tester.core(() async {
      await lifted(DateTime(2026, 10, 3), grams: 17500);
      await lifted(DateTime(2026, 12, 28, 18), grams: 22500);
    });
    await tester.show(you());
    await down(tester, find.text('Getting stronger'));
    await down(tester, find.text('+5 kg'));
    expect(find.text('22.5 kg, since October'), findsOneWidget);
    await tester.ensureVisible(find.text('+5 kg'));
    await tester.pump();
    await tester.tapAndAnswer(find.text('+5 kg'));
    expect(find.byType(ExercisePage), findsOneWidget);
  });

  testWidgets('nothing gained is not called getting stronger', (tester) async {
    await tester.core(() async {
      await lifted(DateTime(2026, 10, 3), grams: 22500);
      await lifted(DateTime(2026, 12, 28, 18), grams: 20000);
    });
    await tester.show(you());
    await down(tester, find.text('Your main lifts'));
    await down(tester, find.text('−2.5 kg'));
    expect(find.text('Getting stronger'), findsNothing);
  });

  testWidgets('Settings and all workouts are slanted buttons', (tester) async {
    await tester.core(() => lifted(DateTime(2026, 12, 28, 18)));
    await tester.show(you());
    await tester.tapAndAnswer(find.widgetWithText(SlantButton, 'Settings'));
    expect(find.byType(SettingsPage), findsOneWidget);
    await tester.tapAndAnswer(find.byTooltip('Back'));
    tester.view.physicalSize = const Size(360, 2400);
    await tester.answer();
    await tester.tapAndAnswer(find.widgetWithText(SlantButton, 'All workouts'));
    expect(find.byType(WorkoutsPage), findsOneWidget);
  });

  testWidgets('years of training fit 320 px at 200% in both themes, with 48 px targets', (tester) async {
    await tester.core(() async {
      await week();
      for (var i = 0; i < 160; i++) {
        final day = DateTime(2026, 12, 28, 18).subtract(Duration(days: i * 7));
        await lifted(DateTime(day.year, day.month, day.day, 18), grams: 142500 - i * 500);
      }
      await lifted(DateTime(2026, 12, 29, 7), exercise: 'lat-pulldown');
      await store.addBodyWeight(grams: 81500, atMs: DateTime(2026, 12, 1).millisecondsSinceEpoch);
    });
    final handle = tester.ensureSemantics();
    for (final dark in [true, false]) {
      await tester.show(you(), textScale: 2, dark: dark);
      tester.view.physicalSize = const Size(320, 700);
      await tester.answer();
      expect(find.text('160 weeks'), findsOneWidget);
      await tester.ensureVisible(said('Back, 1 set'));
      await tester.pump();
      await tester.tap(said('Back, 1 set'));
      await tester.pump();
      for (var i = 0; i < 12; i++) {
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        expect(tester.takeException(), isNull);
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -350));
        await tester.pump();
        await tester.answer();
      }
      await tester.show(const SizedBox());
    }
    handle.dispose();
  });

  testWidgets('today stays inside its block with large text on a narrow phone', (tester) async {
    await tester.show(you(), textScale: 2);
    tester.view.physicalSize = const Size(320, 2400);
    await tester.answer();
    final number = find.text('29');
    final block = find.descendant(
      of: find.ancestor(of: number, matching: find.byType(CalendarDay)),
      matching: find.byType(DecoratedBox),
    );
    expect(tester.getRect(number).left, greaterThanOrEqualTo(tester.getRect(block).left));
    expect(tester.getRect(number).right, lessThanOrEqualTo(tester.getRect(block).right));
  });

  testWidgets('a lift done once says the weight and the reps', (tester) async {
    await tester.core(() => lifted(DateTime(2026, 12, 29, 7), grams: 40823, reps: 10));
    await tester.core(() => changeSettings(settings.value.change(pounds: true)));
    await tester.show(you());
    await down(tester, find.text('90 lb × 10, today'));
    expect(find.textContaining('once'), findsNothing);
  });
}
