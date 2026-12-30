import 'package:fit_app/ui/shapes.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

void main() {
  test('a slanted shape stays inside its box, even when it is narrow', () {
    for (final size in const [Size(312, 60), Size(28, 20), Size(4, 60)]) {
      final bounds = const SlantBorder().getOuterPath(Offset.zero & size).getBounds();
      expect(bounds.left >= 0 && bounds.top >= 0, isTrue, reason: '$size');
      expect(bounds.right <= size.width && bounds.bottom <= size.height, isTrue, reason: '$size');
    }
  });

  testWidgets('buttons keep a big enough target and speak their meaning', (tester) async {
    await tester.show(Center(child: SlantButton('−', () {}, semanticLabel: 'Less weight')));
    expect(tester.getSize(find.byType(SlantButton)).height, greaterThanOrEqualTo(48));
    expect(find.bySemanticsLabel('Less weight'), findsOneWidget);
  });
}
