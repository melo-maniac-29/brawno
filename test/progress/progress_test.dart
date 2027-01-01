import 'dart:ui' show Tristate;

import 'package:fit_app/app.dart';
import 'package:fit_app/progress/body_weight_page.dart';
import 'package:fit_app/progress/graph.dart';
import 'package:fit_app/progress/history_page.dart';
import 'package:fit_app/progress/series.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/ui/parts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../progress_data.dart';
import '../support.dart';
import '../you_data.dart';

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
    expect(say(20000, 25000), '5.0 kg more than in October');
    expect(say(25000, 20000), '5.0 kg less than in October');
    expect(say(20000, 20000), 'the same as in October');
    expect(say(20000, 20000, month: 12), 'the same as on 3 December');
    expect(say(20000, 25000, month: 12), '5.0 kg more than on 3 December');
    expect(say(25000, 20000, help: true), '5.0 kg less help than in October');
    expect(say(20000, 25000, help: true), '5.0 kg more help than in October');
    expect(say(20000, 20000, help: true), 'the same help as in October');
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
    expect(find.text('You have not done this yet.'), findsOneWidget);
    expect(find.byType(LineGraph), findsNothing);
  });

  testWidgets('after a lighter day the best is said first, not how much less it was', (tester) async {
    await tester.core(() async {
      await lifted(DateTime(2026, 10, 3), grams: 22500);
      await lifted(DateTime(2026, 12, 18), grams: 17500);
    });
    await tester.show(history());
    expect(find.text(bound('Your best was 22.5 kg, on 3 October.')), findsOneWidget);
    expect(find.textContaining('less than'), findsNothing);
  });

  testWidgets('history says the change, draws it, and shows the best and every time', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.core(() async {
      await lifted(DateTime(2026, 10, 3), grams: 17500);
      await lifted(DateTime(2026, 12, 18), grams: 22500, reps: 8);
    });
    await tester.show(history());
    expect(find.text('Dumbbell bench press'), findsOneWidget);
    expect(find.text('Last time on 18 December.'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        'Heaviest set, 2 entries. First 17.5 kg on 3 October, latest 22.5 kg on 18 December, best 22.5 kg.',
      ),
      findsOneWidget,
    );
    // The dates of the first and the latest stand under the line, and the latest value over it.
    for (final words in ['3 October', '18 December', '22.5 kg']) {
      expect(find.descendant(of: find.byType(LineGraph), matching: find.text(words)), findsOneWidget);
    }
    // Tapping shows one point and opens nothing.
    final graph = find.descendant(of: find.byType(LineGraph), matching: find.byType(CustomPaint));
    await tester.tapAt(tester.getTopLeft(graph) + const Offset(10, 20));
    await tester.pump();
    expect(find.text('3 October: 17.5 kg, 10 times'), findsOneWidget);
    await tester.drag(graph, const Offset(200, 0));
    await tester.pump();
    expect(find.text('18 December: 22.5 kg, 8 times'), findsOneWidget);
    expect(find.byType(ExerciseHistoryPage), findsOneWidget);

    Future<void> down(String words) =>
        tester.scrollUntilVisible(find.text(words), 100, scrollable: find.byType(Scrollable).first);
    await down('Your best');
    expect(find.text(bound('22.5 kg, 8 times')), findsOneWidget);
    await down('Every time');
    await down('22.5 kg: 8');
    await down('17.5 kg: 10');
    // The rest of the bests have a page of their own, from the row above.
    await tester.scrollUntilVisible(
      find.text('Best for each number of times'),
      -100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tapAndAnswer(find.text('Best for each number of times'));
    for (final words in ['8 times', '10 times', 'Your best single lift, about', 'Most in one set']) {
      expect(find.text(words), findsOneWidget);
    }
    expect(find.text(bound('17.5 kg')), findsOneWidget);
    expect(find.text('Worked out from 22.5 kg, 8 times'), findsOneWidget);
    expect(find.text(bound('28.5 kg')), findsOneWidget);
    handle.dispose();
  });

  testWidgets('what the line shows is chosen on a sheet, and how long by words', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.core(() async {
      await lifted(DateTime(2026, 1, 3), grams: 10000);
      await lifted(DateTime(2026, 10, 3), grams: 17500);
      await lifted(DateTime(2026, 12, 18), grams: 22500);
    });
    await tester.show(history());
    expect(find.text('Last time on 18 December.'), findsOneWidget);
    bool chosen(String words) => tester.getSemantics(find.text(words)).flagsCollection.isSelected == Tristate.isTrue;
    expect(chosen('3 months'), isTrue);
    // Without scrolling: the sentence above stays in view.
    await tester.tap(find.text('1 year'));
    await tester.answer();
    expect(chosen('1 year'), isTrue);
    expect(find.text(bound('10 kg in January, 22.5 kg now.')), findsOneWidget);

    await tester.tap(find.text('Heaviest set'));
    await tester.answer();
    expect(find.text('What to show'), findsOneWidget);
    expect(find.text('Worked out from weight and times'), findsOneWidget);
    expect(find.text('All weight lifted that day'), findsOneWidget);
    await tester.tapAndAnswer(find.text('All weight lifted'));
    expect(find.text('All weight lifted'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^All weight lifted, 3 entries')), findsOneWidget);
    handle.dispose();
  });

  testWidgets('one time says it was once, two times only say when', (tester) async {
    await tester.core(() => lifted(DateTime(2026, 12, 25, 18)));
    await tester.show(history());
    expect(find.text(bound('Once so far: 20 kg, 10 times.')), findsOneWidget);
    expect(find.text('Do it again and the line starts.'), findsOneWidget);
    expect(find.byType(LineGraph), findsNothing);
    expect(find.text('Heaviest set'), findsOneWidget);
    await tester.core(() => lifted(DateTime(2026, 12, 29, 7)));
    dataChanged.value++;
    await tester.answer();
    expect(find.text('Last time today.'), findsOneWidget);
  });

  testWidgets('values are in the person\'s units', (tester) async {
    settings.value = initial.change(pounds: true);
    await tester.core(() => lifted(DateTime(2026, 12, 20), grams: 45359));
    await tester.show(history());
    expect(find.text(bound('Once so far: 100 lb, 10 times.')), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text(bound('100 lb, 10 times')),
      100,
      scrollable: find.byType(Scrollable).first,
    );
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
      for (final text in tester.widgetList<Text>(find.textContaining(RegExp(r'^20 kg: \d+$')))) {
        seen.add(text.data!);
      }
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.answer();
    }
    expect([for (var i = 1; i <= 45; i++) seen.contains('20 kg: $i')], everyElement(isTrue));
  });

  testWidgets('the line draws once, and with less motion it is there at once', (tester) async {
    await tester.core(() async {
      await lifted(DateTime(2026, 10, 3), grams: 17500);
      await lifted(DateTime(2026, 12, 18), grams: 22500);
    });
    await tester.show(history());
    expect(tester.hasRunningAnimations, isFalse);
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.show(const SizedBox());
    await tester.show(history());
    expect(tester.hasRunningAnimations, isFalse);
  });

  Future<List<int>> saved(WidgetTester tester) async => [
    for (final w in await tester.core(() => store.bodyWeights(fromMs: 0, toMs: 8640000000000001))) w.grams,
  ];

  Future<void> type(WidgetTester tester, String keys) async {
    for (final key in keys.split('')) {
      await tester.tap(find.widgetWithText(FilledButton, key));
    }
    await tester.pump();
  }

  Finder ok() => find.widgetWithText(FilledButton, 'OK');

  testWidgets('body weight is written on the pad, changed and deleted', (tester) async {
    await tester.show(BodyWeightPage(now: () => now));
    expect(find.text('Write it down now and then. You see how it changes.'), findsOneWidget);

    await tester.tapAndAnswer(find.text('Add today\u2019s weight'));
    expect(tester.widget<FilledButton>(ok()).onPressed, isNull, reason: 'nothing to save yet');
    await type(tester, '81.5');
    await tester.tapAndAnswer(ok());
    expect(await saved(tester), [81500]);
    expect(find.text('81.5'), findsOneWidget);
    expect(find.text('Today.'), findsOneWidget);

    // The last one stands in the pad, and OK takes it as it is.
    await tester.tapAndAnswer(find.text('Add today\u2019s weight'));
    await tester.tapAndAnswer(ok());
    expect(await saved(tester), [81500, 81500]);

    await tester.tapAndAnswer(find.widgetWithText(ValueRow, '81.5 kg').first);
    await type(tester, '80.2');
    await tester.tapAndAnswer(ok());
    expect((await saved(tester)).toSet(), {80200, 81500});

    await tester.tapAndAnswer(find.widgetWithText(ValueRow, '80.2 kg'));
    await tester.tapAndAnswer(find.text('Delete'));
    await tester.tapAndAnswer(find.text('Keep it'));
    expect(await saved(tester), hasLength(2));
    await tester.tapAndAnswer(find.text('Delete'));
    await tester.tapAndAnswer(find.widgetWithText(BigButton, 'Delete'));
    expect(await saved(tester), [81500]);
  });

  testWidgets('body weight says the change without a colour or a word of praise', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.core(() async {
      await store.addBodyWeight(grams: 78300, atMs: at(10, 3));
      await store.addBodyWeight(grams: 76500, atMs: at(12, 14));
    });
    await tester.show(BodyWeightPage(now: () => now));
    expect(find.text(bound('14 December. 1.8 kg less than in October.')), findsOneWidget);
    expect(
      find.bySemanticsLabel('Body weight, 2 entries. First 78.3 kg on 3 October, latest 76.5 kg on 14 December.'),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('a lift that went up in the same weeks stands beside the weight', (tester) async {
    await tester.core(() async {
      for (final (day, grams) in [(1, 60000), (8, 60000), (22, 65000), (29, 70000)]) {
        await lifted(DateTime(2026, 11, day), grams: grams);
      }
      await store.addBodyWeight(grams: 78300, atMs: at(11, 1));
      await store.addBodyWeight(grams: 77000, atMs: at(11, 14));
    });
    await tester.show(BodyWeightPage(now: () => now));
    expect(find.textContaining('In the same weeks'), findsNothing);
    await tester.core(() => store.addBodyWeight(grams: 76500, atMs: at(11, 30)));
    dataChanged.value++;
    await tester.answer();
    expect(find.text(bound('In the same weeks: dumbbell bench press from 60 to 70 kg.')), findsOneWidget);
  });

  testWidgets('a screen reader steps along the graph and hears each exact value', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.core(() async {
      await store.addBodyWeight(grams: 78300, atMs: at(10, 3));
      await store.addBodyWeight(grams: 76500, atMs: at(12, 14));
    });
    await tester.show(BodyWeightPage(now: () => now));
    final graph = find.bySemanticsLabel(RegExp('^Body weight, 2 entries'));
    expect(
      tester.getSemantics(graph),
      isSemantics(value: '14 December: 76.5 kg', hasDecreaseAction: true, hasIncreaseAction: false),
    );
    tester.semantics.decrease(find.semantics.byLabel(RegExp('^Body weight, 2 entries')));
    await tester.pump();
    expect(tester.getSemantics(graph), isSemantics(value: '3 October: 78.3 kg', hasIncreaseAction: true));
    handle.dispose();
  });

  testWidgets('ten years of weights load and scroll', (tester) async {
    await tester.core(() async {
      for (var i = 0; i < 520; i++) {
        await store.addBodyWeight(grams: 80000 + i, atMs: DateTime(2026, 12, 28 - 7 * i).millisecondsSinceEpoch);
      }
    });
    await tester.show(BodyWeightPage(now: () => now));
    await tester.tapAndAnswer(find.text('All'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('no overflow at 320 x 568 and 200%, and targets are big enough', (tester) async {
    await tester.core(() async {
      await lifted(DateTime(2026, 10, 3), grams: 17500);
      await lifted(DateTime(2026, 12, 28), grams: 22500);
      await store.addBodyWeight(grams: 81500, atMs: at(12, 1));
      await store.addBodyWeight(grams: 80500, atMs: at(12, 20));
    });
    final handle = tester.ensureSemantics();
    for (final dark in [true, false]) {
      for (final page in [history(), BodyWeightPage(now: () => now)]) {
        await tester.show(page, textScale: 2, dark: dark);
        tester.view.physicalSize = const Size(320, 568);
        await tester.answer();
        for (var i = 0; i < 6; i++) {
          expect(tester.takeException(), isNull);
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
          await tester.pumpAndSettle();
        }
      }
    }
    // The pad fits too.
    await tester.tapAndAnswer(find.text('Add today\u2019s weight'));
    expect(tester.takeException(), isNull);
    handle.dispose();
  });
}
