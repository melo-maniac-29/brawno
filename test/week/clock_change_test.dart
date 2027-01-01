// Days are counted on the calendar: one with a clock change is not 24 hours long. ./check runs this
// in a zone that has such days, since not every zone does.
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/week/week.dart';
import 'package:flutter_test/flutter_test.dart';

/// The zone ./check names; empty otherwise.
const _zone = String.fromEnvironment('CLOCK_CHANGES');

void main() {
  final changes = DateTime(2026).timeZoneOffset != DateTime(2026, 7).timeZoneOffset;

  test('a week across a clock change has each date once, at midnight', () {
    expect(changes, isTrue, reason: 'the clocks must change in $_zone');
    // Both Sundays the clocks change in New York: 8 March and 1 November.
    for (final monday in [DateTime(2026, 3, 2), DateTime(2026, 10, 26)]) {
      final days = daysFrom(monday, 14);
      for (final (i, day) in days.indexed) {
        final date = DateTime.utc(monday.year, monday.month, monday.day + i);
        expect((dateText(day), day.hour), (dateText(date), 0));
        expect(weekStart(day), days[i - i % 7]);
      }
    }
  }, skip: !changes && _zone.isEmpty ? 'needs a zone with clock changes; ./check runs it in one' : false);
}
