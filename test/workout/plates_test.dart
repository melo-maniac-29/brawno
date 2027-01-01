// The plates for each side of the bar, on a set, and the bar's weight in Settings.
import 'package:fit_app/app.dart';
import 'package:fit_app/src/rust/api/store.dart' as api;
import 'package:fit_app/you/settings_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../live_support.dart';
import '../live_ui.dart';
import '../support.dart';
import '../you_data.dart' show YouTester;

void main() {
  useLiveModel();

  Future<int> squats() => saveRoutine([
    item('barbell-squat', [planned(grams: 67500, reps: 5), planned(grams: 20000, reps: 5)]),
    item(bench, [planned(grams: 22500, reps: 10)]),
  ]);

  testWidgets('a set with a barbell says what goes on each side, and other sets say nothing', (tester) async {
    await tester.open(routine: squats);
    expect(find.text('Each side: 20 + 2.5 + 1.25 kg'), findsOneWidget);
    await tester.hit(done());
    await tester.hit(find.text('Skip rest'));
    expect(find.text('The bar alone'), findsOneWidget);
    await tester.hit(done());
    await tester.hit(find.text('Skip rest'));
    expect(find.textContaining('Each side'), findsNothing);
    expect(find.text('The bar alone'), findsNothing);
  });

  testWidgets('a weight the plates do not make says nothing', (tester) async {
    await tester.open(
      routine: () => saveRoutine([
        item('barbell-squat', [planned(grams: 61000, reps: 5)]),
      ]),
    );
    expect(find.textContaining('Each side'), findsNothing);
  });

  testWidgets('Settings has the weight of the bar, and the plates follow it', (tester) async {
    await tester.show(const SettingsPage());
    final row = find.text('The empty bar');
    await tester.scrollUntilVisible(row, 80, scrollable: find.byType(Scrollable).first);
    expect(find.text('20 kg'), findsOneWidget);
    await tester.tapAndAnswer(row);
    await tester.tapAndAnswer(find.text('15 kg').last);
    expect((await tester.core(api.settings)).barGrams, 15000);
    expect(settings.value.barGrams, 15000);
    await tester.pumpWidget(const SizedBox());
    await tester.open(routine: squats);
    expect(find.text('Each side: 25 + 1.25 kg'), findsOneWidget);
  });

  testWidgets('it fits a narrow phone with large text', (tester) async {
    await tester.open(routine: squats, textScale: 2, size: const Size(320, 568));
    expect(tester.takeException(), isNull);
  });
}
