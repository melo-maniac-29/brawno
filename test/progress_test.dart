import 'package:fit_app/app.dart';
import 'package:fit_app/progress/body_weight_page.dart';
import 'package:fit_app/progress/graph.dart';
import 'package:fit_app/progress/history_page.dart';
import 'package:fit_app/progress/series.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/you/you_tab.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'progress_data.dart';
import 'support.dart';
import 'you_data.dart';

const bench = 'dumbbell-bench-press';

void main() {
  useRealStore();
  final initial = settings.value;
  setUp(() => settings.value = initial);

  final now = DateTime(2026, 12, 29, 9);
  int at(int month, int day) => DateTime(2026, month, day, 18).millisecondsSinceEpoch;
  String kg(int grams) => '${grams / 1000} kg';

  test('a change is said from the first point to the latest, also when less is better', () {
    String? say(int from, int to, {bool help = false, int month = 10}) =>
        changeText([(ms: at(month, 3), value: from), (ms: at(12, 20), value: to)], kg, now, help: help);
    expect(say(20000, 25000), 'up 5.0 kg since October');
    expect(say(25000, 20000), 'down 5.0 kg since October');
    expect(say(20000, 20000), 'the same as in October');
    expect(say(20000, 20000, month: 12), 'the same as on 3 December');
    expect(say(20000, 25000, month: 12), 'up 5.0 kg since 3 December');
    expect(say(25000, 20000, help: true), '5.0 kg less help than in October');
    expect(say(20000, 25000, help: true), '5.0 kg more help than in October');
    expect(changeText([(ms: at(10, 3), value: 1)], kg, now), isNull);
    expect(changeText([], kg, now), isNull);
  });

  test('a graph is read out with its first, latest and best value', () {
    final points = [(ms: at(10, 3), value: 30000), (ms: at(11, 3), value: 20000), (ms: at(12, 3), value: 25000)];
    expect(
      graphSays('Heaviest set', points, kg, now),
      'Heaviest set, 3 entries. First 30.0 kg on 3 October, latest 25.0 kg on 3 December, best 30.0 kg.',
    );
    expect(graphSays('Least help', points, kg, now, lower: true), endsWith('best 20.0 kg.'));
    expect(graphSays('Longest', points.sublist(0, 1), kg, now), 'Longest, one entry: 30.0 kg on 3 October.');
  });

  Widget history() => ExerciseHistoryPage(bench, now: () => now);

  testWidgets('an exercise never done says so in one line', (tester) async {
    await tester.show(history());
    expect(find.text('You have not done Dumbbell bench press yet.'), findsOneWidget);
    expect(find.byType(LineGraph), findsNothing);
  });

  testWidgets('history says the change, draws it, and shows the best', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.core(() async {
      await lifted(DateTime(2026, 10, 3), grams: 17500);
      await lifted(DateTime(2026, 12, 20), grams: 22500);
    });
    await tester.show(history());
    expect(find.text('Dumbbell bench press is up 5 kg since October.'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        'Heaviest set, 2 entries. First 17.5 kg on 3 October, latest 22.5 kg on 20 December, best 22.5 kg.',
      ),
      findsOneWidget,
    );
    // Tapping shows one point and opens nothing.
    final graph = find.descendant(of: find.byType(LineGraph), matching: find.byType(CustomPaint));
    await tester.tapAt(tester.getTopLeft(graph) + const Offset(10, 20));
    await tester.pump();
    expect(find.text('17.5 kg, 3 October'), findsOneWidget);
    await tester.drag(graph, const Offset(200, 0));
    await tester.pump();
    expect(find.text('22.5 kg, 20 December'), findsOneWidget);
    expect(find.byType(ExerciseHistoryPage), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Estimated one rep max'), 100, scrollable: find.byType(Scrollable).first);
    expect(find.text('22.5 kg × 10'), findsWidgets);
    handle.dispose();
  });

  testWidgets('values are in the person\'s units', (tester) async {
    settings.value = initial.change(pounds: true);
    await tester.core(() => lifted(DateTime(2026, 12, 20), grams: 45359));
    await tester.show(history());
    expect(find.text('100 lb'), findsWidgets);
  });

  testWidgets('a long history comes a page at a time, without gaps or repeats', (tester) async {
    await tester.core(() async {
      for (var i = 0; i < 45; i++) {
        await lifted(DateTime(2026, 6, 1).add(Duration(days: i)), reps: i + 1);
      }
    });
    await tester.show(history());
    final seen = <String>{};
    for (var i = 0; i < 40; i++) {
      for (final text in tester.widgetList<Text>(find.textContaining(RegExp(r'^20 kg × \d+$')))) {
        seen.add(text.data!);
      }
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.answer();
    }
    expect([for (var i = 1; i <= 45; i++) seen.contains('20 kg × $i')], everyElement(isTrue));
  });

  Widget you() => Scaffold(
    body: SafeArea(child: YouTab(now: () => now)),
  );
  Future<void> down(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(finder, 200, scrollable: find.byType(Scrollable).first);
    await tester.answer();
  }

  testWidgets('You shows the main lifts and this week by muscle', (tester) async {
    await tester.core(() async {
      await lifted(DateTime(2026, 10, 3), grams: 17500);
      // Sunday belongs to the week before.
      await lifted(DateTime(2026, 12, 27, 23), grams: 20000);
      await lifted(DateTime(2026, 12, 28), grams: 22500);
    });
    await tester.show(you());
    await down(tester, find.bySemanticsLabel('Chest, 1 set'));
    await down(tester, find.text('Since Monday, counted for the main muscle of each exercise.'));
    await down(tester, find.text('+5 kg'));
    expect(find.text('22.5 kg, since October'), findsOneWidget);
  });

  testWidgets('You says so when nothing is recent, and hides what a new person has none of', (tester) async {
    await tester.show(you());
    await down(tester, find.text('Not logged yet'));
    expect(find.text('Sets for each muscle this week'), findsNothing);
    await tester.core(() => lifted(DateTime(2026, 1, 5)));
    dataChanged.value++;
    await tester.answer();
    await tester.scrollUntilVisible(
      find.text('Nothing done in the last 3 months.'),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await down(tester, find.text('No sets yet since Monday.'));
  });

  testWidgets('body weight is added with a comma, changed and deleted', (tester) async {
    await tester.show(BodyWeightPage(now: () => now));
    expect(find.textContaining('Nothing logged yet'), findsOneWidget);

    Future<void> save(String typed) async {
      await tester.enterText(find.byType(TextField), typed);
      await tester.pump();
      await tester.tapAndAnswer(find.widgetWithText(MainButton, 'Save'));
    }

    await tester.tapAndAnswer(find.text('Add weight'));
    expect(tester.widget<MainButton>(find.widgetWithText(MainButton, 'Save')).onPressed, isNull);
    await save('81,5');
    Future<List<int>> saved() async => [
      for (final w in await tester.core(() => store.bodyWeights(fromMs: 0, toMs: 8640000000000001))) w.grams,
    ];
    expect(await saved(), [81500]);
    expect(find.text('81.5 kg, today.'), findsOneWidget);

    await tester.tapAndAnswer(find.widgetWithText(Ruled, '81.5 kg'));
    await save('80.2');
    expect(await saved(), [80200]);

    await tester.tapAndAnswer(find.widgetWithText(Ruled, '80.2 kg'));
    await tester.tapAndAnswer(find.text('Delete'));
    await tester.tapAndAnswer(find.text('Keep it'));
    expect(await saved(), [80200]);
    await tester.tapAndAnswer(find.text('Delete'));
    await tester.tapAndAnswer(find.text('Delete').last);
    expect(await saved(), isEmpty);
  });

  testWidgets('no overflow at 200% on a narrow phone, and targets are big enough', (tester) async {
    await tester.core(() async {
      await lifted(DateTime(2026, 10, 3), grams: 17500);
      await lifted(DateTime(2026, 12, 28), grams: 22500);
      await store.addBodyWeight(grams: 81500, atMs: at(12, 1));
      await store.addBodyWeight(grams: 80500, atMs: at(12, 20));
    });
    for (final dark in [true, false]) {
      for (final page in [history(), BodyWeightPage(now: () => now), you()]) {
        await tester.show(page, textScale: 2, dark: dark);
        tester.view.physicalSize = const Size(320, 700);
        await tester.answer();
        for (var i = 0; i < 6; i++) {
          await tester.drag(find.byType(Scrollable).first, const Offset(0, -500));
          await tester.pump();
        }
        expect(tester.takeException(), isNull);
      }
    }
    final handle = tester.ensureSemantics();
    for (final page in [history(), BodyWeightPage(now: () => now)]) {
      await tester.show(page);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    }
    handle.dispose();
  });
}
