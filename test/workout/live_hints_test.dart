// What is asked once: may the phone say when a rest is over?
import 'package:fit_app/app.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/live_page.dart';
import 'package:fit_app/you/settings_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../live_support.dart';
import '../live_ui.dart';
import '../support.dart';

const question = 'Tell you when rest is over?';

extension on WidgetTester {
  Future<void> begin({double textScale = 1}) async {
    await runAsync(() async => live.start(await upper()));
    await show(const LivePage(), textScale: textScale);
    if (textScale == 2) view.physicalSize = const Size(320, 640);
    await answer();
    await pump(const Duration(seconds: 1));
  }
}

void main() {
  useLiveModel();
  setUp(() async => settings.value = await store.settings());

  testWidgets('the first rest asks first, before Android does', (tester) async {
    alert.permitted = false;
    await tester.begin();
    expect(find.text(question), findsNothing, reason: 'not before anything was done');
    await tester.hit(done());
    expect(find.text(question), findsOneWidget);
    expect((alert.asked, alert.at), (0, null));

    await tester.hit(find.text('Yes, tell me'));
    expect(alert.asked, 1);
    expect(find.text(question), findsNothing);
    // The rest that runs is told of at once.
    expect(alert.at, 1090000);
  });

  for (final (answer, grants, asked) in [('No, thanks', true, 0), ('Yes, tell me', false, 1)]) {
    testWidgets('$answer, and Android saying ${grants ? 'yes' : 'no'}, is the last time it asks', (tester) async {
      alert.permitted = false;
      alert.grants = grants;
      await tester.begin();
      await tester.hit(done());
      await tester.hit(find.text(answer));
      expect((alert.asked, alert.at), (asked, null));
      expect((await tester.runAsync(store.settings))!.noAlerts, isTrue);

      await tester.hit(find.text('Skip rest'));
      await tester.hit(done());
      expect((alert.asked, alert.at), (asked, null));
      await tester.pumpWidget(const SizedBox());
      await tester.show(const LivePage());
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(question), findsNothing);
    });
  }

  testWidgets('the question fits at 200% on a small phone', (tester) async {
    alert.permitted = false;
    tester.view.physicalSize = const Size(320, 640);
    await tester.begin(textScale: 2);
    await tester.hit(done());
    expect(tester.takeException(), isNull);
    expect(find.text(question), findsOneWidget);
    await tester.hit(find.text('No, thanks'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the sheets fit at 200% and are easy to hit', (tester) async {
    await tester.begin(textScale: 2);
    for (final open in [marks, () => find.text('Machine taken?')]) {
      await tester.hit(open());
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await tester.tapAt(const Offset(20, 8));
      await tester.answer();
      await tester.pump(const Duration(seconds: 1));
    }
  });

  testWidgets('Settings turns the alert off and on again', (tester) async {
    await tester.begin();
    await tester.hit(done());
    expect(alert.at, isNotNull);
    await tester.show(const SettingsPage());
    const label = 'Tell me when rest is over';
    bool on() => tester.widget<SwitchRow>(find.widgetWithText(SwitchRow, label)).value;
    expect(on(), isTrue);

    await tester.hit(find.text(label));
    expect((on(), alert.at), (false, null));
    await tester.hit(find.text(label));
    expect((on(), alert.at, settings.value.noAlerts), (true, 1090000, false));
  });

  testWidgets('Settings says where to look when Android still refuses', (tester) async {
    alert.permitted = false;
    alert.grants = false;
    await tester.show(const SettingsPage());
    await tester.hit(find.text('Tell me when rest is over'));
    expect(alert.asked, 1);
    expect(find.textContaining("phone's settings"), findsOneWidget);
    expect(tester.widget<SwitchRow>(find.widgetWithText(SwitchRow, 'Tell me when rest is over')).value, isFalse);
  });
}
