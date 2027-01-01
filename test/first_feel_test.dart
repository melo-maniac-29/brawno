// After the first set of an exercise never done before the rest asks how the weight was.
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'live_support.dart';
import 'live_ui.dart';
import 'support.dart';

void main() {
  useLiveModel();

  testWidgets('three words after the first set, and the next set follows the answer', (tester) async {
    await tester.open();
    await tester.hit(done());
    await tester.answerQuickly(1);
    expect(find.text('How was the weight?'), findsOneWidget);
    await tester.hit(find.widgetWithText(PillButton, 'Too heavy'));
    await tester.runAsync(() => live.settledSet(live.benchSets[1].id));
    await tester.pump();
    expect(live.benchSets.map((s) => s.values.weightGrams), [22500, 20000, 20000]);
    expect(find.textContaining('20 kg'), findsOneWidget);
  });

  testWidgets('who ignores it is asked nothing more once the second set is done', (tester) async {
    await tester.open();
    await tester.hit(done());
    await tester.answerQuickly(1);
    await tester.runAsync(() => live.skipRest());
    await tester.pump();
    await tester.hit(done());
    await tester.answerQuickly(2);
    expect(find.text('Rest'), findsOneWidget);
    expect(find.text('How was the weight?'), findsNothing);
    expect(live.benchSets.map((s) => s.values.weightGrams), [22500, 22500, 22500]);
  });

  testWidgets('it fits a narrow phone with large text', (tester) async {
    await tester.open(textScale: 2, size: const Size(320, 568));
    await tester.hit(done());
    await tester.answerQuickly(1);
    expect(find.text('Too light'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
