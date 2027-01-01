import 'package:fit_app/ui/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support.dart';

void main() {
  testWidgets('buttons keep a big enough target and speak their meaning', (tester) async {
    await tester.show(Center(child: PillButton('−', () {}, semanticLabel: 'Less weight')));
    expect(tester.getSize(find.byType(PillButton)).height, greaterThanOrEqualTo(48));
    expect(find.bySemanticsLabel('Less weight'), findsOneWidget);
  });
}
