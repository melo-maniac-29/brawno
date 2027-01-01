import 'package:fit_app/main.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../library_support.dart';
import '../support.dart';

void main() {
  useRealStore();
  useFakeClips();

  test('the week of a day starts on the day the app says', () {
    // Sunday 27 December 2026.
    expect(weekStart(DateTime(2026, 12, 27)), DateTime(2026, 12, 21));
    expect(weekStart(DateTime(2026, 12, 28)), DateTime(2026, 12, 28));
    expect(leadingBlanks(DateTime(2026, 11)), 6); // It starts on a Sunday.
    expect(weekdayLetters.join(), 'MTWTFSS');
  });

  testWidgets('the date picker starts the week on the same day as the calendar', (tester) async {
    await tester.pumpWidget(const FitApp()); // not inside another app, whose pickers it would use
    await tester.answer();
    showDatePicker(
      context: tester.element(find.byType(Scaffold).first),
      initialDate: DateTime(2026, 12, 15),
      firstDate: DateTime(2026),
      lastDate: DateTime(2027),
    ).ignore();
    await tester.pumpAndSettle();
    double column(String day) => tester.getCenter(find.text(day)).dx;
    // Monday 7 is left of Sunday 13, which ends its week.
    expect(column('7'), lessThan(column('13')));
    expect(column('7'), lessThan(column('6')));
  });
}
