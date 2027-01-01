import 'package:fit_app/progress/year.dart';
import 'package:fit_app/progress/year_marks.dart';
import 'package:fit_app/progress/series.dart';
import 'package:fit_app/progress/year_page.dart';
import 'package:fit_app/progress/your_year.dart';
import 'package:fit_app/share/load.dart';
import 'package:fit_app/share/share_page.dart';
import 'package:fit_app/ui/painted_body.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/you/you_tab.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fonts.dart';
import 'live_support.dart';
import 'progress_data.dart';
import 'support.dart';
import 'you_data.dart';

final now = DateTime(2026, 12, 30, 19);

/// [count] workouts, every other day back from today, a little heavier with time.
Future<void> train(WidgetTester t, int count) => t.core(() async {
  for (var i = count - 1; i >= 0; i--) {
    await lifted(DateTime(2026, 12, 30 - i * 2, 18), grams: 20000 + 100 * (count - i));
  }
});

void main() {
  useLiveModel();
  setUpAll(loadAppFonts);

  Widget you([DateTime? at]) => Scaffold(
    body: SafeArea(child: YouTab(now: () => at ?? now)),
  );

  Future<void> down(WidgetTester t, Finder f) async {
    await t.scrollUntilVisible(f, 100, scrollable: find.byType(Scrollable).first);
    await t.ensureVisible(f);
    await t.pump();
  }

  testWidgets('no workout: no year on You, and the page says where it starts', (t) async {
    await t.show(you());
    expect(find.widgetWithText(ValueRow, 'Your year'), findsNothing);
    await t.show(YearPage(now: () => now));
    expect(find.text('Your first workout starts this page.'), findsOneWidget);
    expect(find.text('Share a picture'), findsNothing);
  });

  testWidgets('one workout: on You and as a page, read in one sentence', (t) async {
    final handle = t.ensureSemantics();
    await train(t, 1);
    await t.show(you());
    await down(t, find.widgetWithText(ValueRow, 'Your year'));
    await t.tapAndAnswer(find.widgetWithText(ValueRow, 'Your year'));
    expect(find.byType(YearPage), findsOneWidget);
    expect(find.bySemanticsLabel('1 workout, this week. The first of many.'), findsOneWidget);
    expect(find.bySemanticsLabel('December 1'), findsOneWidget);
    expect(find.text('Year by year'), findsNothing);
    handle.dispose();
  });

  testWidgets('the last 4 weeks: both sides of the body and the parts with the most sets', (t) async {
    await train(t, 12);
    await t.show(YearPage(now: () => now));
    await down(t, find.text('Chest'));
    expect(find.byType(PaintedBody), findsNWidgets(2));
    expect(find.text('12 sets'), findsOneWidget);
    await t.tapAndAnswer(find.text('Chest'));
    expect(find.text('What you train'), findsOneWidget);
  });

  testWidgets('400 workouts: year by year, and the number is that of the marks', (t) async {
    await train(t, 400);
    await t.show(YearPage(now: () => now));
    final dots = t.widget<MonthDots>(find.byType(MonthDots).first);
    final counted = t.widget<Counted>(find.byType(Counted));
    // One dot for each workout that the number counts.
    expect(counted.count, dots.months.fold(0, (sum, m) => sum + m.$2));
    expect(find.text('Year by year'), findsOneWidget);
    expect(find.text('2025'), findsOneWidget);
    await t.tapAndAnswer(find.text('Share a picture'));
    expect(find.byType(SharePage), findsOneWidget);
    expect(find.text('The last 52 weeks'), findsOneWidget);
  });

  testWidgets('"Your 2026" is a row on You from 27 December, from four workouts on', (t) async {
    await train(t, 3);
    await t.show(you());
    expect(find.text('Your 2026'), findsNothing);
    await train(t, 1);
    await t.pumpWidget(const SizedBox());
    await t.show(you(DateTime(2026, 12, 26, 12)));
    expect(find.text('Your 2026'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.show(you(DateTime(2027, 1, 15, 12)));
    await down(t, find.text('Your 2026'));
    expect(find.text('Your 2026'), findsOneWidget);
  });

  Future<Review> review(WidgetTester t) async => yearInReview(await t.core(() => trainedDays(now)), now)!;

  testWidgets('Your 2026: how many, what got strongest, then share it', (t) async {
    await train(t, 8);
    final r = await review(t);
    await t.show(YourYearPage(r, now: () => now));
    expect(find.text('Your 2026'), findsOneWidget);
    expect(find.text(bound('workouts, in 3 weeks')), findsOneWidget);
    await t.tapAndAnswer(find.text('Next'));
    await t.pumpAndSettle();
    expect(find.text('Dumbbell bench press'), findsOneWidget);
    expect(find.text('kg. In December it was 20.1.'), findsOneWidget);
    expect(find.text('Close'), findsOneWidget);
    await t.tapAndAnswer(find.text('Share my year'));
    expect(find.byType(SharePage), findsOneWidget);
    expect(find.text('Dumbbell bench press: 20.1 to 20.8 kg'), findsOneWidget);
  });

  testWidgets('a page without something true to say is left out', (t) async {
    await t.core(() async {
      for (var i = 1; i <= 4; i++) {
        await lifted(DateTime(2026, 12, i, 18));
      }
    });
    await t.show(YourYearPage(await review(t), now: () => now));
    expect(find.text('Next'), findsNothing);
    expect(find.text('Share my year'), findsOneWidget);
  });

  testWidgets('after more than a year away there is no "0 workouts", and the earlier years are there', (t) async {
    await t.core(() => lifted(DateTime(2025, 3, 3, 18)));
    await t.show(you());
    await down(t, find.text('Earlier years'));
    expect(find.widgetWithText(ValueRow, 'Your year'), findsNothing);
    expect(find.textContaining('0 workouts'), findsNothing);
    await t.tapAndAnswer(find.text('Earlier years'));
    expect(find.byType(YearPage), findsOneWidget);
    expect(find.text('Year by year'), findsOneWidget);
    expect(find.text('2025'), findsOneWidget);
    expect(find.byType(Counted), findsNothing);
    expect(find.text('Share a picture'), findsNothing);
  });

  testWidgets('everything holds at 320 wide with text at 200%, with less motion', (t) async {
    await train(t, 400);
    final r = await review(t);
    t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    for (final page in [YearPage(now: () => now), YourYearPage(r, now: () => now)]) {
      await t.pumpWidget(const SizedBox());
      await t.show(page, textScale: 2, dark: false);
      t.view.physicalSize = const Size(320, 568);
      await t.answer();
      expect(t.takeException(), isNull);
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    }
    // The second page is there at once.
    await t.tap(find.text('Next'));
    await t.pump();
    await t.pump();
    expect(find.text('Share my year'), findsOneWidget);
    expect(find.text('Next'), findsNothing);
    expect(t.hasRunningAnimations, isFalse);
  });
}
