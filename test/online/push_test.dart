// Messages through Google on the phone: nothing before a yes, what the service is told, the question,
// the Alerts page and the tap on a message. Android's part is in PushWordsTest.java.
import 'dart:convert';

import 'package:fit_app/meet/meet.dart';
import 'package:fit_app/online/links.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/people_page.dart';
import 'package:fit_app/online/push.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/you/alerts_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../library_support.dart' hide bench, planned;
import '../live_support.dart';
import '../support.dart';
import 'fake.dart';

class _Phone implements PushPhone {
  final log = <String>[];

  @override
  Future<String?> on(String account) async {
    log.add('on');
    return 'fid_0000000000000001';
  }

  @override
  Future<void> off() async => log.add('off');

  @override
  Future<void> known(String account, String inbox) async => log.add('known $inbox');
}

class _Alerts implements MeetAlerts {
  var cleared = 0;
  @override
  Future<void> clear() async => cleared++;
  @override
  Future<void> set(List<MeetAlert> alerts) async {}
  @override
  Future<void> ask() async {}
}

void main() {
  useLiveModel();
  late FakeService service;
  late _Phone phone;
  const address = '/v1/me/push/fid_0000000000000001';

  Future<void> start(WidgetTester tester, {bool adult = true}) async {
    service = FakeService()
      ..answers.addAll({
        'GET /v1/me': FakeService.me(adult: adult),
        'GET /v1/me/inbox': {'now': 0, 'meets': <Object>[], 'more': false},
        'GET /v1/me/friends': {'items': <Object>[], 'next': null},
        'PUT $address': null,
        'DELETE $address': null,
      });
    online = await signedIn(service, adult: adult);
    phone = _Phone();
    push = Push(online!, phone);
    meets = Meets(online!, alerts: _Alerts());
    final (made, told) = (meets!, push!);
    addTearDown(() {
      made.dispose();
      told.dispose();
      meets = null;
      push = null;
      online = null;
    });
  }

  String sent() => jsonEncode([
    for (final (i, r) in service.requests.indexed)
      if (r == 'PUT $address') (service.asked[i].body as Map)['kinds'],
  ]);

  testWidgets('nothing is registered before a yes, and under 18 never', (tester) async {
    await start(tester);
    await tester.core(push!.sync);
    expect(phone.log, isEmpty);
    await tester.core(() => push!.answer(false));
    expect(phone.log, isEmpty);
    expect(service.requests.where((r) => r.contains('/push/')), isEmpty);

    await start(tester, adult: false);
    await tester.core(() => push!.answer(true));
    expect(phone.log, isEmpty);
  });

  testWidgets('a yes registers, each switch says its kinds, and both off takes the address back', (tester) async {
    await start(tester);
    await tester.core(() => push!.answer(true));
    expect(phone.log, ['on']);
    await tester.core(() => push!.set(FromOthers.meets, false));
    await tester.core(() => push!.set(FromOthers.trainer, false));
    expect(sent(), '[["asked","answered","changed","cancelled","started","trainer"],["trainer"]]');
    expect(service.requests.last, 'DELETE $address');
    expect(phone.log.last, 'off');
  });

  testWidgets('coming back to the app does not tell the service the same again that day', (tester) async {
    await start(tester);
    await tester.core(() => push!.answer(true));
    await tester.core(push!.sync);
    await tester.core(push!.sync);
    expect(service.requests.where((r) => r == 'PUT $address'), hasLength(1));
    // Off and on again is told.
    for (final on in [false, true]) {
      await tester.core(() => push!.answer(on));
    }
    expect(service.requests.where((r) => r == 'PUT $address'), hasLength(2));
  });

  testWidgets('without Android’s permission nothing is registered', (tester) async {
    await start(tester);
    alert
      ..permitted = false
      ..grants = false;
    await tester.core(() => push!.answer(true));
    expect(phone.log, isEmpty);
  });

  testWidgets('signing out turns it off', (tester) async {
    await start(tester);
    await tester.core(() => push!.answer(true));
    service.answers['DELETE /v1/sessions/current'] = null;
    await tester.core(online!.signOut);
    expect(phone.log.last, 'off');
  });

  testWidgets('a sign-in the service ended takes away what is shown', (tester) async {
    await start(tester);
    await tester.core(() => push!.answer(true));
    service.answers['GET /v1/me/inbox'] = FakeService.error(401, 'signed_out');
    await tester.core(() => meets!.sync(force: true));
    expect(online!.signedIn, isFalse);
    expect(phone.log.last, 'off');
    expect((meets!.alerts as _Alerts).cleared, 1);
  });

  testWidgets('the question is asked once, with the reason first', (tester) async {
    await start(tester);
    alert.permitted = false;
    await tester.show(
      Builder(
        builder: (context) => TextButton(onPressed: () => askForAlerts(context), child: const Text('go')),
      ),
    );
    await tester.hit(find.text('go'));
    expect(find.text('Get a message when something changes?'), findsOneWidget);
    expect(alert.asked, 0);
    await tester.hit(find.text('Not now'));
    expect(alert.asked, 0);
    expect(phone.log, isEmpty);
    await tester.hit(find.text('go'));
    expect(find.text('Get a message when something changes?'), findsNothing);
  });

  testWidgets('what the service gives is handed to Android', (tester) async {
    await start(tester);
    meets!.onInbox = phone.known;
    await tester.core(() => meets!.sync(force: true));
    expect(phone.log.single, contains('"meets":[]'));
  });

  testWidgets('Alerts has a switch for each, and says when Android has them off', (tester) async {
    await start(tester);
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('phone'), (call) async {
      calls.add(call.method);
      return null;
    });
    alert
      ..permitted = false
      ..grants = false;
    await tester.show(const AlertsPage());
    expect(find.text('Alerts are off for Brawno.'), findsOneWidget);
    for (final name in ['Rest is over', 'Before a workout with others', 'Invitations and answers']) {
      expect(tester.widget<SwitchRow>(find.widgetWithText(SwitchRow, name)).value, isFalse, reason: name);
    }
    expect(find.textContaining('They hold no names'), findsOneWidget);
    await tester.hit(find.text('Turn on'));
    expect(calls, ['alertSettings']);

    alert.grants = true;
    await tester.hit(find.text('Turn on'));
    expect(find.text('Alerts are off for Brawno.'), findsNothing);
    await tester.hit(find.text('Invitations and answers'));
    expect(sent(), '[["asked","answered","changed","cancelled","started"]]');
  });

  testWidgets('Alerts fits 320 by 568 with large words', (tester) async {
    await start(tester);
    alert.permitted = false;
    await tester.show(const AlertsPage(), textScale: 2);
    tester.view.physicalSize = const Size(320, 568);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a tapped message opens its page, and nothing when signed out', (tester) async {
    await start(tester);
    String? waiting = 'open/people';
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('online'), (call) async {
      if (call.method != 'takeLink') return null;
      final link = waiting;
      waiting = null;
      return link;
    });
    await tester.show(
      Builder(
        builder: (context) => TextButton(onPressed: () => openSharedPlan(context), child: const Text('go')),
      ),
    );
    await tester.hit(find.text('go'));
    expect(find.byType(PeoplePage), findsOneWidget);
    expect(service.requests, contains('GET /v1/me/inbox'));

    await tester.pumpWidget(const SizedBox());
    service.answers['DELETE /v1/sessions/current'] = null;
    await tester.core(online!.signOut);
    waiting = 'open/people';
    await tester.show(
      Builder(
        builder: (context) => TextButton(onPressed: () => openSharedPlan(context), child: const Text('go')),
      ),
    );
    await tester.hit(find.text('go'));
    expect(find.byType(PeoplePage), findsNothing);
  });
}
