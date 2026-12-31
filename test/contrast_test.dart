// The colours hold: 4.5 to 1 for words, 3 to 1 for shapes that say something.
import 'dart:io';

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
      for (final (under, ground) in [('bg', c.bg), ('up', c.up)]) {
        // dim on up is also every turned-off button.
        for (final (words, color) in [('ink', c.ink), ('dim', c.dim)]) {
          expect(_ratio(color, ground), greaterThanOrEqualTo(4.5), reason: '$words on $under');
        }
      }
      expect(_ratio(c.bg, c.ink), greaterThanOrEqualTo(4.5), reason: 'the main button and the note');
    });

    test('$name: shapes', () {
      // Days, set marks and the dots of a year. Sheets have the ground of the page.
      for (final (under, ground) in [('bg', c.bg)]) {
        for (final (shape, color) in [('planned', c.planned), ('mark', c.mark), ('ink', c.ink)]) {
          expect(_ratio(color, ground), greaterThanOrEqualTo(3), reason: '$shape on $under');
        }
      }
      expect(_ratio(c.onHot, c.hot), greaterThanOrEqualTo(4.5), reason: 'what stands on done');
    });
  }

  test('the window before the first screen has the colours of the theme', () {
    String hex(Color color) => '#${(color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}';
    String read(String folder) => File('android/app/src/main/res/$folder/colors.xml').readAsStringSync();
    expect(read('values'), contains(hex(AppColors.light.bg)));
    expect(read('values-night'), contains(hex(AppColors.dark.bg)));
  });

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
