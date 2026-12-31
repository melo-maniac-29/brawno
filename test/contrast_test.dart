// The colours hold: 4.5 to 1 for words, 3 to 1 for shapes that say something.
import 'package:fit_app/online/graphs.dart';
import 'package:fit_app/progress/year.dart';
import 'package:fit_app/progress/year_marks.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

double _ratio(Color a, Color b) {
  final x = a.computeLuminance() + 0.05, y = b.computeLuminance() + 0.05;
  return x > y ? x / y : y / x;
}

void main() {
  for (final (name, c) in [('dark', AppColors.dark), ('light', AppColors.light)]) {
    test('$name: words', () {
      for (final (under, ground) in [('bg', c.bg), ('up', c.up), ('up2', c.up2)]) {
        // dim on up2 is also every turned-off button.
        for (final (words, color) in [('ink', c.ink), ('dim', c.dim), ('hotText', c.hotText)]) {
          expect(_ratio(color, ground), greaterThanOrEqualTo(4.5), reason: '$words on $under');
        }
      }
      expect(_ratio(c.bg, c.ink), greaterThanOrEqualTo(4.5), reason: 'the main button and the note');
    });

    test('$name: shapes', () {
      // Day bars, set marks and the marks of a year, on pages and sheets. None of them stands on up2.
      for (final (under, ground) in [('bg', c.bg), ('up', c.up)]) {
        for (final (shape, color) in [('planned', c.planned), ('hot', c.hot), ('ink', c.ink)]) {
          expect(_ratio(color, ground), greaterThanOrEqualTo(3), reason: '$shape on $under');
        }
      }
      expect(_ratio(Colors.white, c.hot), greaterThanOrEqualTo(3), reason: 'the tick on red');
    });
  }

  testWidgets('a year nobody sees yet is paler in its marks, not in its words', (tester) async {
    final now = DateTime(2026, 12, 30);
    final year = YearMarksData.from([now], now)!;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: Material(child: YearGraph(year, now, pale: true)),
      ),
    );
    Finder faded(Finder of) => find.ancestor(of: of, matching: find.byType(Opacity));
    expect(faded(find.byType(YearMarks)), findsOneWidget);
    expect(faded(find.text(year.since(now))), findsNothing);
  });
}
