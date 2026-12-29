// What is said once: Swap and How to do it in the first workout, and why alerts, at the first rest.
import 'package:fit_app/app.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/live_page.dart';
import 'package:fit_app/you/settings_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'live_support.dart';
import 'support.dart';

const hint = 'Machine taken? Tap Swap. For a demo, tap How to do it.';
const question = 'Hear when rest is over, also with the app closed?';

extension on WidgetTester {
  Future<void> open({double textScale = 1, bool dark = true}) async {
    await runAsync(() async => live.start(await upper()));
    await show(const LivePage(), textScale: textScale, dark: dark);
    if (textScale == 2) view.physicalSize = const Size(320, 640);
    await pump(Settle.time);
  }

  Future<void> hit(String text) async {
    final target = text == 'Done'
        ? find.bySemanticsLabel(RegExp(', set ${live.current!.$2 + 1} not done\$')).first
        : find.text(text);
    await ensureVisible(target);
    await pump();
    await tap(target);
    await answer();
    await pump(Settle.time);
  }
}

void main() {
  useLiveModel();
  setUp(() async => settings.value = await store.settings());

  testWidgets('Swap and How to do it are pointed out until the first set is done, and never again', (tester) async {
    await tester.open();
    expect(find.text(hint), findsOneWidget);
    await tester.hit('Done');
    expect(find.text(hint), findsNothing);
    expect((await tester.runAsync(store.settings))!.pointedOut, isTrue);
    await tester.runAsync(live.discard);
    await tester.open();
    expect(find.text(hint), findsNothing);
  });

  testWidgets('the hint fits at 200% and does not stop logging', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    await tester.open(textScale: 2);
    expect(tester.takeException(), isNull);
    expect(find.text(hint), findsOneWidget);
    expect(find.text('How to do it'), findsWidgets);
    await tester.ensureVisible(find.byTooltip(RegExp('^More, ')).first);
    await tester.pump();
    await tester.tap(find.byTooltip(RegExp('^More, ')).first);
    await tester.answer();
    expect(find.text('Choose another exercise for today'), findsOneWidget);
    expect(find.text('3D and common mistakes'), findsOneWidget);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await tester.hit('Cancel');
    await tester.hit('Done');
    expect(live.done, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('at the first rest a line says why, before Android asks', (tester) async {
    alert.permitted = false;
    await tester.open();
    expect(find.text(question), findsNothing);
    await tester.hit('Done');
    expect(find.text(question), findsOneWidget);
    expect((alert.asked, alert.at), (0, null));
    expect(find.text('1:30'), findsOneWidget); // The timer runs meanwhile.

    await tester.hit('Alert me');
    expect((alert.asked, alert.at), (1, 1090000));
    expect(find.text(question), findsNothing);
  });

  for (final (answer, grants, asked) in [('No thanks', true, 0), ('Alert me', false, 1)]) {
    testWidgets('$answer, and Android saying ${grants ? 'yes' : 'no'}, is the last time it asks', (tester) async {
      alert.permitted = false;
      alert.grants = grants;
      await tester.open();
      await tester.hit('Done');
      await tester.hit(answer);
      expect((alert.asked, alert.at), (asked, null));
      expect((await tester.runAsync(store.settings))!.noAlerts, isTrue);

      await tester.hit('Skip');
      await tester.hit('Done');
      expect(find.text(question), findsNothing);
      expect(find.text('1:30'), findsOneWidget);
      expect((alert.asked, alert.at), (asked, null));
    });
  }

  testWidgets('the question fits at 200% on a small phone', (tester) async {
    alert.permitted = false;
    tester.view.physicalSize = const Size(320, 640);
    await tester.open(textScale: 2);
    await tester.hit('Done');
    expect(tester.takeException(), isNull);
    expect(find.text(question), findsOneWidget);
  });

  testWidgets('Settings turns the alert off and on again', (tester) async {
    await tester.open();
    await tester.hit('Done');
    expect(alert.at, isNotNull);
    await tester.show(const SettingsPage());
    const label = 'Alert when rest is over';
    bool on() => tester.widget<SwitchRow>(find.widgetWithText(SwitchRow, label)).value;
    expect(on(), isTrue);

    await tester.hit(label);
    expect((on(), alert.at), (false, null));
    await tester.hit(label);
    expect((on(), alert.at, settings.value.noAlerts), (true, 1090000, false));
  });

  testWidgets('Settings says where to look when Android still refuses', (tester) async {
    alert.permitted = false;
    alert.grants = false;
    await tester.show(const SettingsPage());
    await tester.hit('Alert when rest is over');
    expect(alert.asked, 1);
    expect(find.textContaining('phone settings'), findsOneWidget);
    expect(tester.widget<SwitchRow>(find.widgetWithText(SwitchRow, 'Alert when rest is over')).value, isFalse);
  });
}
