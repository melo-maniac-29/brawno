// The first minute, walked whole: once where all goes well, and once where every step goes wrong
// once and is got past, without losing what was answered.
import 'dart:io';

import 'package:fit_app/app.dart';
import 'package:fit_app/main.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fonts.dart';
import '../library_support.dart' show LibraryTester;
import '../live_support.dart';
import '../online/fake.dart';
import '../support.dart';
import '../week_support.dart';

const _files = MethodChannel('files');
const _plan = '''{"format":1,"title":"Ana twice","author":"Ana","place":"none","days":2,
 "week":[null,0,null,null,null,0,null],
 "routines":[{"name":"Floor","exercises":[{"id":"push-up","sets":[{"count":3,"reps":[5,10],"rest":60}]}]}]}''';

final _google = find.bySemanticsLabel('Sign in with Google');

extension on WidgetTester {
  Future<void> tapOn(Finder finder) async {
    if (finder.evaluate().isEmpty) await scrollUntilVisible(finder, 200, scrollable: find.byType(Scrollable).last);
    await ensureVisible(finder);
    await pump();
    await tap(finder);
    await pump(const Duration(milliseconds: 400));
    await answer();
    await pump(const Duration(seconds: 1));
  }

  Future<void> see(Finder finder) async {
    for (var i = 0; i < 20 && finder.evaluate().isEmpty; i++) {
      await answer();
    }
    expect(finder, findsWidgets);
  }

  Future<void> back() async {
    await binding.handlePopRoute();
    await answer();
    await pump(const Duration(seconds: 1));
  }

  /// The app as it starts, on a phone that has [vault].
  Future<void> start(FakeService service, FakeVault vault, {FakeGoogle? google}) async {
    await pumpWidget(const SizedBox());
    final part = online = fakeOnline(service, google: google, vault: vault);
    await runAsync(part.load);
    await show(const Shell(), dark: false);
    view.physicalSize = const Size(360, 780) * view.devicePixelRatio;
    await answer();
    await pump(const Duration(seconds: 1));
  }

  /// The year on the page of a new account: an adult is asked no month.
  Future<void> born(String year) async {
    expect(widget<TextField>(find.byType(TextField)).autofocus, isTrue, reason: 'the keyboard is open');
    expect(find.textContaining('so we have to ask'), findsNothing);
    await enterText(find.byType(TextField), year);
    await pump();
    // Someone of age is asked no more: the page goes on by itself.
    if (DateTime.now().year - int.parse(year) <= 18) await tapOn(find.text('Continue'));
  }
}

FakeService _service() {
  final service = FakeService()
    ..signsIn()
    ..answers['POST /v1/me/opened'] = {'adult': true};
  service.answers['POST /v1/sessions'] = (Asked request) => (request.body! as Map)['born'] == null
      ? FakeService.error(409, 'birth_date_needed')
      : {'token': 'session-token', 'expires_at': 0, 'account_id': FakeService.myId};
  return service;
}

void main() {
  useAppFonts();
  useLiveModel();
  setUp(() {
    rootBundle.clear();
    plans = ShippedPlans();
    // A Monday: a plan of three days starts today.
    on(0);
  });
  tearDown(() => online = null);

  testWidgets('a new person goes from the first screen to the first workout', (tester) async {
    await tester.start(_service(), FakeVault());
    await tester.tapOn(find.text('Find my plan'));
    await tester.tapOn(find.text('Next'));
    await tester.tapOn(find.text('Next'));
    await tester.tapOn(find.text('Show my week'));
    await tester.see(find.text('Use this plan'));
    await tester.tapOn(find.text('Use this plan'));

    await tester.see(find.text('Keep your plan'));
    expect(find.text('Saved on this phone'), findsOneWidget);
    // The whole usual week, on whatever day it was made: the page does not ask the clock.
    expect(find.textContaining('Full body'), findsNWidgets(3));
    expect(find.byType(TabNav), findsNothing);
    await tester.tapOn(_google);
    await tester.see(find.text('When were you born?'));
    await tester.born('1990');

    await tester.see(find.byType(TabNav));
    await tester.see(find.text('Start'));
    expect(find.textContaining('Full body'), findsWidgets);
    expect((await tester.core(store.weeks)).single.active, isTrue);
  });

  testWidgets('every step goes wrong once, and nothing is lost', (tester) async {
    final service = _service();
    final vault = FakeVault();
    final google = FakeGoogle();
    final sessions = service.answers['POST /v1/sessions'];
    await tester.start(service, vault, google: google);

    // Back out of each question: the answers stand.
    await tester.tapOn(find.text('Find my plan'));
    await tester.tapOn(find.text('At home, with dumbbells'));
    await tester.tapOn(find.text('Next'));
    await tester.tapOn(find.bySemanticsLabel('2 days a week'));
    await tester.tapOn(find.text('Next'));
    await tester.back();
    await tester.back();
    await tester.tapOn(find.text('Next'));
    await tester.tapOn(find.text('Next'));
    await tester.tapOn(find.text('Show my week'));
    await tester.see(find.text('Use this plan'));

    // The app is closed before the plan is taken: it begins again, with nothing saved.
    await tester.start(service, vault, google: google);
    expect(find.text('Find my plan'), findsOneWidget);
    expect(await tester.core(store.routines), isEmpty);
    await tester.tapOn(find.text('Find my plan'));
    await tester.tapOn(find.text('Next'));
    await tester.tapOn(find.text('Next'));
    await tester.tapOn(find.text('Show my week'));
    await tester.see(find.text('Use this plan'));

    // The plan cannot be saved the first time.
    Future<void> sql(String command) async {
      final result = await tester.runAsync(() => Process.run('sqlite3', [storePath, command]));
      expect(result!.exitCode, 0, reason: '${result.stderr}');
    }

    await sql("CREATE TRIGGER full BEFORE INSERT ON routines BEGIN SELECT RAISE(ABORT, 'No room left'); END");
    await tester.tapOn(find.text('Use this plan'));
    expect(find.textContaining('No room left'), findsOneWidget);
    await sql('DROP TRIGGER full');
    await tester.pump(const Duration(seconds: 10));
    await tester.tapOn(find.text('Use this plan'));
    await tester.see(find.text('Keep your plan'));
    final week = (await tester.core(store.weeks)).single.id;

    // Google's window is closed.
    google.token = null;
    await tester.tapOn(_google);
    expect(find.text('You closed Google’s window. Nothing was saved.'), findsOneWidget);
    google.token = 'google-token';

    // No internet, a fault of ours, and too many at once.
    service.offline = true;
    await tester.tapOn(_google);
    await tester.see(find.text('No internet right now'));
    // Back leads to the sign-in page, by the arrow and by the phone's own.
    await tester.tapOn(find.byTooltip('Back'));
    await tester.see(find.text('Keep your plan'));
    await tester.tapOn(_google);
    await tester.see(find.text('No internet right now'));
    await tester.back();
    await tester.see(find.text('Keep your plan'));
    await tester.tapOn(_google);
    await tester.see(find.text('No internet right now'));
    service.offline = false;
    for (final (answer, heading) in [
      (FakeService.error(500, 'internal'), 'We cannot sign you in right now'),
      (FakeService.error(429, 'rate_limited'), 'That did not work'),
    ]) {
      service.answers['POST /v1/sessions'] = answer;
      await tester.tapOn(find.text('Try again'));
      await tester.see(find.text(heading));
    }
    service.answers['POST /v1/sessions'] = sessions;

    // Closed on a problem page: the sign-in page again, the plan still there.
    await tester.start(service, vault, google: google);
    await tester.see(find.text('Keep your plan'));
    await tester.tapOn(_google);
    await tester.see(find.text('When were you born?'));

    // Back from the month of birth, for another Google account.
    await tester.tapOn(find.byTooltip('Back'));
    await tester.see(find.text('Keep your plan'));
    await tester.tapOn(_google);

    // A slip of the finger in the year is asked about, and put right.
    await tester.born('2015');
    await tester.tapOn(find.text('Change it'));

    // The token has run out meanwhile: once more from Google, without typing the date again.
    service.answers['POST /v1/sessions'] = FakeService.error(401, 'bad_token');
    // Four digits of someone of age go on by themselves.
    await tester.enterText(find.byType(TextField), '1990');
    await tester.see(find.text('That did not work'));
    service.answers['POST /v1/sessions'] = sessions;
    await tester.tapOn(find.text('Try again'));

    await tester.see(find.byType(TabNav));
    await tester.see(find.text('Start'));
    expect((await tester.core(store.weeks)).single.id, week);
  });

  testWidgets('a plan file that starts the app waits behind sign-in and opens after it', (tester) async {
    var received = true;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_files, (call) async {
      if (call.method != 'takeReceived' || !received) return null;
      received = false;
      return _plan;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_files, null));
    settings.value = settings.value.change(welcomed: true);
    final service = FakeService()
      ..signsIn()
      ..answers['POST /v1/me/opened'] = {'adult': true};
    await tester.start(service, FakeVault());
    await tester.see(find.text('Welcome back'));
    expect(received, isTrue, reason: 'not taken while the sign-in page is up');
    await tester.tapOn(_google);
    await tester.see(find.text('Use this plan'));
    await tester.tapOn(find.text('Use this plan'));
    await tester.see(find.byType(TabNav));
    expect([for (final r in await tester.core(store.routines)) r.name], ['Floor']);
  });
}
