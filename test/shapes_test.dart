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

  testWidgets('the stripes say how many sets are done', (tester) async {
    await tester.show(
      const SetStripes(
        [
          [true, false],
          [],
          [false],
        ],
        current: (0, 1),
      ),
    );
    expect(find.bySemanticsLabel('1 of 3 sets done'), findsOneWidget);
    await tester.show(const SetStripes([]));
    expect(tester.takeException(), isNull);
  });

  testWidgets('sixty sets fit on a small phone', (tester) async {
    await tester.show(SetStripes(List.filled(15, List.filled(4, true))));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the curves draw at any point of the rest', (tester) async {
    for (final part in [-1.0, 0.0, 0.5, 1.0, 9.0]) {
      await tester.show(Center(child: SizedBox(height: 180, child: Bowls(part))));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('buttons keep a big enough target and speak their meaning', (tester) async {
    await tester.show(Center(child: SideButton('−', () {}, semanticLabel: 'Less weight')));
    expect(tester.getSize(find.byType(SideButton)).height, greaterThanOrEqualTo(48));
    expect(find.bySemanticsLabel('Less weight'), findsOneWidget);
  });
}
