// An exercise done with one's own weight, with and without weight added: 0 kg is never written.
import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/progress/history_page.dart';
import 'package:fit_app/share/load.dart';
import 'package:fit_app/you/you_tab.dart';
import 'package:fit_app/progress/series.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../library_support.dart' show useFakeClips;
import '../progress_data.dart';
import '../support.dart';
import '../you_data.dart';

void main() {
  useRealStore();
  useFakeClips();
  final initial = settings.value;
  setUp(() => settings.value = initial);

  final now = DateTime(2026, 12, 29, 9);
  const pull = 'pull-ups';
  Future<int> done(DateTime at, {int grams = 0, int reps = 5}) => lifted(at, exercise: pull, grams: grams, reps: reps);
  Widget you() => Scaffold(
    body: SafeArea(child: YouTab(now: () => now)),
  );

  /// Every word and every label on the screen.
  String written(WidgetTester tester) =>
      [for (final text in tester.widgetList<RichText>(find.byType(RichText))) text.text.toPlainText()].join('\n');
  final noWeight = RegExp(r'(?<![\d.])0 (kg|kilograms)');

  Future<void> show(WidgetTester tester, Widget page) async {
    await tester.show(page);
    tester.view.physicalSize = const Size(360, 2400);
    await tester.answer();
  }

  testWidgets('on You, without added weight the reps are said', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.core(() => done(DateTime(2026, 12, 28, 18)));
    await show(tester, you());
    expect(find.text(bound('Once so far: 5 times, yesterday.')), findsOneWidget);
    expect(find.bySemanticsLabel('Pull ups. Once so far: 5 times, yesterday.'), findsOneWidget);
    expect(written(tester), isNot(matches(noWeight)));
    handle.dispose();
  });

  testWidgets('on You, added weight has its plus, and leaving it off counts the reps', (tester) async {
    await tester.core(() => done(DateTime(2026, 11, 1), grams: 10000));
    await tester.core(() => done(DateTime(2026, 12, 1), grams: 10000));
    await show(tester, you());
    expect(find.textContaining(bound('+10 kg')), findsWidgets);

    await tester.pumpWidget(const SizedBox());
    await tester.core(() => done(DateTime(2026, 12, 29, 7), reps: 8));
    await show(tester, you());
    // Stronger in reps since the first time.
    expect(find.text(bound('5 times in November, 8 times now.')), findsOneWidget);
    expect(written(tester), isNot(matches(noWeight)));
  });

  testWidgets('what grew in added weight says then and now, each with its plus', (tester) async {
    await tester.core(() async {
      await done(DateTime(2026, 11, 1), grams: 5000);
      await done(DateTime(2026, 12, 1), grams: 5000);
      await done(DateTime(2026, 12, 28), grams: 10000);
    });
    await show(tester, you());
    expect(find.text(bound('+5 kg in November, +10 kg now.')), findsOneWidget);
  });

  for (final (name, page) in <(String, Widget Function())>[
    ('the exercise page', () => ExercisePage(pull, now: () => now)),
    ('the exercise over time', () => ExerciseHistoryPage(pull, now: () => now)),
  ]) {
    testWidgets('$name writes no 0 kg', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.core(() async {
        await done(DateTime(2026, 11, 1));
        await done(DateTime(2026, 12, 28), reps: 7);
      });
      await show(tester, page());
      expect(written(tester), contains('times'));
      expect(written(tester), isNot(matches(noWeight)));
      expect(written(tester), isNot(contains('added')));
      handle.dispose();
    });

    testWidgets('$name writes added weight with its plus', (tester) async {
      await tester.core(() async {
        await done(DateTime(2026, 11, 1));
        await done(DateTime(2026, 12, 28), grams: 10000);
      });
      await show(tester, page());
      expect(written(tester), contains('+10 kg'));
      expect(written(tester), isNot(matches(noWeight)));
    });
  }

  testWidgets('a picture and the year say no 0 kg', (tester) async {
    await tester.core(() => done(DateTime(2026, 11, 2, 18)));
    final second = await tester.core(() => done(DateTime(2026, 12, 2, 18), grams: 10000));
    final shared = await tester.core(() => sharedWorkout(second));
    expect(shared.rows.single.weight, '+10 kg');
    expect((shared.best?.weight, shared.best?.before), ('+10', null));
    final grown = (await tester.core(() => strongestOf(2026)))!;
    expect(grownLine(grown), 'Pull ups: from no added weight to +10 kg');
    expect((sharedLift(grown).now, sharedLift(grown).then), ('+10', 'In November it was without added weight.'));
  });
}
