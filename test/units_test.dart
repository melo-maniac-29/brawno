import 'package:fit_app/first/units.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('pounds and miles only where the region uses them', () {
    for (final country in ['US', 'LR', 'MM']) {
      expect(unitsFor(country), (pounds: true, miles: true), reason: country);
    }
    expect(unitsFor('GB'), (pounds: false, miles: true));
    for (final country in ['DE', 'IN', 'CA', 'AU', null, '']) {
      expect(unitsFor(country), (pounds: false, miles: false), reason: '$country');
    }
  });
}
