import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/week/today_page.dart';
import 'package:fit_app/week/week.dart';
import 'package:fit_app/week/week_page.dart';
import 'package:fit_app/workout/live_page.dart';
import 'package:fit_app/workout/routine_page.dart';
import 'package:fit_app/you/past_workout_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:material_ui/material_ui.dart';

import '../fonts.dart';
import '../library_support.dart';
import '../live_support.dart' show clock;
import '../support.dart';
import '../week_support.dart';

const _page = Scaffold(body: TodayPage());

extension on WidgetTester {
  /// The week sheet, over Today.
  Future<void> openSheet() async {
    await load(_page);
    await hit(find.byType(DayBars));
  }
}

void main() {
  useAppFonts();
  useThursday();

  testWidgets('seven days with their workouts, what is done and what is today', (tester) async {
    final semantics = tester.ensureSemantics();
    final ids = await tester.usualWeek();
    await tester.done(ids.push, 0);
    await tester.openSheet();
    expect(find.text('This week'), findsOneWidget);
    expect(find.text('Rest'), findsNWidgets(3));
    expect(find.text('done'), findsOneWidget);
    expect(find.text('today'), findsOneWidget);
    expect(find.text('Change my plan'), findsOneWidget);
    for (final row in ['Monday', 'Friday', 'Sunday']) {
      final box = find.ancestor(of: find.text(row), matching: find.byType(InkWell)).first;
      expect(tester.getSize(box).height, greaterThanOrEqualTo(56), reason: row);
    }
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    semantics.dispose();
  });

  testWidgets('a done day opens its workout', (tester) async {
    final ids = await tester.usualWeek();
    await tester.done(ids.push, 0);
    await tester.openSheet();
    await tester.hit(find.text('Monday'));
    expect(find.byType(PastWorkoutPage), findsOneWidget);
  });

  testWidgets('a day to come can be done today', (tester) async {
    await tester.usualWeek();
    await tester.openSheet();
    await tester.hit(find.text('Friday'));
    expect(find.text('Another workout on Friday'), findsOneWidget);
    expect(find.text('Rest on Friday'), findsOneWidget);
    expect(find.text('Only this Friday changes.'), findsOneWidget);
    await tester.hit(find.text('Do it today'));
    expect(find.byType(LivePage), findsOneWidget);
    expect((await tester.core(store.activeWorkout))!.name, 'Push');
  });

  testWidgets('another workout on Friday changes Friday and leaves today', (tester) async {
    final ids = await tester.usualWeek();
    await tester.openSheet();
    await tester.hit(find.text('Friday'));
    await tester.hit(find.text('Another workout on Friday'));
    await tester.hit(find.text('Pull'));
    await tester.hit(find.text('Put it on Friday'));
    final days = await tester.core(() => viewWeek(date(3)));
    expect((days[4].routineId, days[4].changed), (ids.pull, true));
    expect((days[3].routineId, days[3].changed), (ids.legs, false));
  });

  testWidgets('rest on Friday, and back to the week', (tester) async {
    final ids = await tester.usualWeek();
    await tester.openSheet();
    await tester.hit(find.text('Friday'));
    await tester.hit(find.text('Rest on Friday'));
    var days = await tester.core(() => viewWeek(date(3)));
    expect((days[4].routineId, days[4].changed), (null, true));
    await tester.hit(find.byType(DayBars));
    await tester.hit(find.text('Friday'));
    await tester.hit(find.text('Back to the plan'));
    days = await tester.core(() => viewWeek(date(3)));
    expect((days[4].routineId, days[4].changed), (ids.push, false));
  });

  testWidgets('a rest day to come takes a workout, a rest day gone by takes nothing', (tester) async {
    await tester.usualWeek();
    await tester.openSheet();
    await tester.hit(find.text('Wednesday'));
    expect(find.text('This week'), findsOneWidget, reason: 'still the week');
    await tester.hit(find.text('Saturday'));
    expect(find.text('A workout on Saturday'), findsOneWidget);
    expect(find.text('Do it today'), findsNothing);
    expect(find.text('Rest on Saturday'), findsNothing);
  });

  testWidgets('a missed day can be done today, and nothing else about it', (tester) async {
    await tester.usualWeek();
    await tester.openSheet();
    await tester.hit(find.text('Monday'));
    expect(find.text('Another workout on Monday'), findsNothing);
    await tester.hit(find.text('Do it today'));
    expect((await tester.core(store.activeWorkout))!.name, 'Push');
  });

  testWidgets('while a workout runs another day is only looked at', (tester) async {
    final ids = await tester.usualWeek();
    await tester.core(() => store.startWorkout(routineId: ids.pull, nowMs: clock));
    await tester.openSheet();
    await tester.hit(find.text('Friday'));
    for (final gone in ['Do it today', 'Another workout on Friday', 'Rest on Friday']) {
      expect(find.text(gone), findsNothing);
    }
    await tester.hit(find.text('See the exercises'));
    expect(find.byType(RoutinePage), findsOneWidget);
  });

  testWidgets('Change my plan opens the week page', (tester) async {
    await tester.usualWeek();
    await tester.openSheet();
    await tester.scrollUntilVisible(find.text('Change my plan'), 100, scrollable: find.byType(Scrollable).last);
    await tester.hit(find.text('Change my plan'));
    expect(find.byType(WeekPage), findsOneWidget);
  });

  testWidgets('fits 320 px at 200%', (tester) async {
    await tester.usualWeek();
    await tester.load(_page, textScale: 2);
    tester.view.physicalSize = const Size(320, 568);
    await tester.answer();
    await tester.hit(find.byType(DayBars));
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(find.text('Change my plan'), 200, scrollable: find.byType(Scrollable).last);
    expect(tester.takeException(), isNull);
  });
}
