// The sign-in before the app is used: the first start, every way it can fail, and the way back in.
import 'dart:async';
import 'dart:io';

import 'package:fit_app/app.dart';
import 'package:fit_app/main.dart';
import 'package:fit_app/online/account_rows.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/profile_page.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/backup/backup.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/you/privacy_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fonts.dart';
import '../library_support.dart' show LibraryTester;
import '../live_support.dart';
import 'fake.dart';
import '../support.dart';
import '../week_support.dart';

const _channel = MethodChannel('online');
final _google = find.bySemanticsLabel('Sign in with Google');

extension on WidgetTester {
  /// Taps and lets the core and the service answer.
  Future<void> tapOn(Finder finder) async {
    // Large words put the buttons below the fold.
    if (finder.evaluate().isEmpty) await scrollUntilVisible(finder, 200, scrollable: find.byType(Scrollable).first);
    await ensureVisible(finder);
    await pump();
    await tap(finder);
    await pump(const Duration(milliseconds: 400));
    await answer();
    await pump(const Duration(seconds: 1));
  }

  /// The app's online part on a phone that has [vault], read as at a start.
  Future<void> _new(FakeService service, {FakeGoogle? google, FakeVault? vault}) async {
    final part = online = fakeOnline(service, google: google, vault: vault);
    await runAsync(part.load);
  }

  Future<void> open({double textScale = 1, bool dark = true, Size? size}) async {
    await show(const Shell(), textScale: textScale, dark: dark);
    if (size != null) view.physicalSize = size;
    await answer();
    await pump(const Duration(seconds: 1));
  }

  /// The year, and the month where the page asks for it.
  Future<void> toBorn({String? month, required String year}) async {
    await enterText(find.byType(TextField), year);
    await pump();
    if (month != null) {
      await tapOn(find.text('Choose'));
      await tapOn(find.text(month));
    }
    await tapOn(find.text('Continue'));
  }
}

FakeService _service() => FakeService()
  ..signsIn()
  ..answers['POST /v1/me/opened'] = {'adult': true};

void main() {
  useAppFonts();
  useLiveModel();
  setUp(() {
    rootBundle.clear();
    plans = ShippedPlans();
    on(3);
    // Someone who is past the welcome: a plan is taken, or they updated.
    settings.value = settings.value.change(welcomed: true);
  });
  tearDown(() => online = null);

  testWidgets('someone who updated signs in before the tabs, and every workout is there after it', (tester) async {
    await tester.done(await tester.workoutOf('Push', bench), 0);
    final before = await tester.core(() => store.workouts(limit: 10));
    await tester._new(_service());
    await tester.open();
    expect(find.text('One step first'), findsOneWidget);
    expect(find.textContaining('Your workouts stay on this phone.'), findsOneWidget);
    expect(find.text('Save my workouts to a file'), findsOneWidget);
    expect(find.byType(TabNav), findsNothing);
    await tester.tapOn(_google);
    expect(find.byType(TabNav), findsOneWidget);
    expect((await tester.core(() => store.workouts(limit: 10))).length, before.length);
  });

  testWidgets('the sign-in page is short, and what is kept is one tap away', (tester) async {
    await tester._new(_service());
    await tester.open();
    expect(find.text('Welcome back'), findsOneWidget);
    expect(
      find.text('Sign in with Google. You only do this once, then Brawno works without internet.'),
      findsOneWidget,
    );
    expect(find.text('Save my workouts to a file'), findsNothing);
    expect(find.textContaining('Not your email'), findsNothing);
    expect(find.byType(Icon), findsNothing);
    await tester.tapOn(find.text('What does Brawno keep?'));
    expect(find.textContaining('unless you choose to share them'), findsOneWidget);
    expect(find.textContaining('Not your name, unless you make a profile'), findsOneWidget);
    expect(find.text('Why an account?'), findsOneWidget);
    await tester.tapOn(find.text('Privacy page'));
    expect(find.byType(PrivacyPage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(seconds: 1));
    await tester.tapOn(find.text('Close'));
    expect(find.text('Why an account?'), findsNothing);
  });

  testWidgets('the chosen plan is kept, also when the app is closed on the sign-in page', (tester) async {
    settings.value = settings.value.change(welcomed: false);
    final service = _service();
    final vault = FakeVault();
    await tester._new(service, vault: vault);
    await tester.open();
    await tester.tapOn(find.text('Find my plan'));
    await tester.tapOn(find.text('Next'));
    await tester.tapOn(find.text('Next'));
    await tester.tapOn(find.text('Show my week'));
    await tester.until(find.text('Use this plan'));
    await tester.tapOn(find.text('Use this plan'));
    await tester.until(find.text('Keep your plan'));
    expect(find.byType(TabNav), findsNothing);
    final week = await tester.activeWeek();

    // Closed and opened again.
    await tester.pumpWidget(const SizedBox());
    await tester._new(service, vault: vault);
    await tester.open();
    expect(find.text('Keep your plan'), findsOneWidget);
    await tester.tapOn(_google);
    expect(find.byType(TabNav), findsOneWidget);
    expect((await tester.activeWeek()).id, week.id);
  });

  testWidgets('closing Google\'s window is said, and nothing more', (tester) async {
    await tester._new(_service(), google: FakeGoogle()..token = null);
    await tester.open();
    await tester.tapOn(_google);
    expect(find.text('You closed Google’s window. Nothing was saved.'), findsOneWidget);
    expect(find.text('Welcome back'), findsOneWidget);
  });

  testWidgets('no internet has its own page, and Try again goes on', (tester) async {
    final service = _service()..offline = true;
    await tester._new(service);
    await tester.open();
    await tester.tapOn(_google);
    expect(find.text('No internet right now'), findsOneWidget);
    expect(find.text('Signing in needs it once. Your plan is saved on this phone.'), findsOneWidget);
    expect(find.text('What does Brawno keep?'), findsNothing, reason: 'heading, what to do, button');
    expect(find.byType(TabNav), findsNothing);
    service.offline = false;
    await tester.tapOn(find.text('Try again'));
    expect(find.byType(TabNav), findsOneWidget);
  });

  testWidgets('when the internet is back the page tries again by itself', (tester) async {
    final service = _service()..offline = true;
    await tester._new(service);
    await tester.open();
    await tester.tapOn(_google);
    expect(find.text('No internet right now'), findsOneWidget);
    // Still none: the page stays as it is, and nothing flickers.
    await tester.pump(const Duration(seconds: 6));
    await tester.answer();
    expect(find.text('No internet right now'), findsOneWidget);
    expect(find.widgetWithText(BigButton, 'Try again'), findsOneWidget);
    service.offline = false;
    await tester.pump(const Duration(seconds: 6));
    await tester.answer();
    expect(find.byType(TabNav), findsOneWidget);
  });

  for (final (what, answer, heading) in [
    ('a fault of ours', FakeService.error(500, 'internal'), 'We cannot sign you in right now'),
    ('a used-up day', FakeService.error(429, 'daily_limit'), 'We cannot sign you in right now'),
    ('too many at once', FakeService.error(429, 'rate_limited'), 'That did not work'),
    ('a refused token', FakeService.error(401, 'bad_token'), 'That did not work'),
    ('a closed account', FakeService.error(403, 'barred'), 'This account was closed'),
    ('someone too young', FakeService.error(403, 'too_young'), 'Brawno is for 16 and over'),
  ]) {
    testWidgets('$what has its own page, without a way past', (tester) async {
      await tester._new(_service()..answers['POST /v1/sessions'] = answer);
      await tester.open();
      await tester.tapOn(_google);
      expect(find.text(heading), findsOneWidget);
      expect(find.byType(TabNav), findsNothing);
      expect(online!.locked, isTrue);
    });
  }

  testWidgets('a phone without a Google account is offered the settings', (tester) async {
    final asked = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (call) async => asked.add(call.method));
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null));
    final google = FakeGoogle()..fails = PlatformException(code: 'no_account');
    await tester._new(_service(), google: google);
    await tester.open();
    await tester.tapOn(_google);
    expect(find.text('This phone has no Google account yet'), findsOneWidget);
    await tester.tapOn(find.text('Open settings'));
    expect(asked, contains('addAccount'));
    google.fails = null;
    await tester.tapOn(find.text('Try again'));
    expect(find.byType(TabNav), findsOneWidget);
  });

  testWidgets('a phone that cannot sign in with Google is told so, and can still save its workouts', (tester) async {
    await tester.done(await tester.workoutOf('Push', bench), 0);
    final sent = <String>[];
    final send = sendFile, folder = documentsFolder;
    sendFile = (name, text) async => sent.add(name);
    final temp = await tester.runAsync(() => Directory.systemTemp.createTemp('gate'));
    documentsFolder = () async => temp!;
    addTearDown(() {
      sendFile = send;
      documentsFolder = folder;
    });
    await tester._new(_service(), google: FakeGoogle()..fails = PlatformException(code: 'no_google'));
    await tester.open();
    await tester.tapOn(_google);
    expect(find.text('This phone cannot sign in with Google'), findsOneWidget);
    await tester.tapOn(find.text('Save my workouts to a file'));
    expect(sent.single, startsWith('brawno-backup-'));
  });

  testWidgets('a new account is asked the month of birth, and a child is asked again before anything is sent', (
    tester,
  ) async {
    final service = _service();
    service.answers['POST /v1/sessions'] = (Asked request) => (request.body! as Map)['born'] == null
        ? FakeService.error(409, 'birth_date_needed')
        : {'token': 'session-token', 'expires_at': 0, 'account_id': FakeService.myId};
    await tester._new(service);
    await tester.open();
    await tester.tapOn(_google);
    expect(find.text('When were you born?'), findsOneWidget);
    expect(find.text('Choose'), findsNothing, reason: 'the year comes first, and the month only where it decides');
    int sessions() => service.asked.where((a) => a.path == '/v1/sessions').length;
    expect(sessions(), 1);

    await tester.toBorn(year: '2015');
    expect(find.text('Born in 2015?'), findsOneWidget);
    await tester.tapOn(find.text('Change it'));
    expect(sessions(), 1, reason: 'nothing is sent before they say it is right');

    // 17 this year or 18 already: only the month says which.
    final unsure = DateTime.now().year - 18;
    await tester.enterText(find.byType(TextField), '$unsure');
    await tester.pump();
    expect(find.text('Choose the month too.'), findsOneWidget);
    expect(tester.widget<BigButton>(find.widgetWithText(BigButton, 'Continue')).onPressed, isNull);
    await tester.tapOn(find.text('Choose'));
    await tester.tapOn(find.text('March'));
    expect(find.text('Choose the month too.'), findsNothing);

    // An adult is asked the year alone, and a month chosen before does not count.
    await tester.enterText(find.byType(TextField), '1990');
    await tester.pump();
    expect(find.text('March'), findsNothing);
    // It goes on by itself: the year alone decides.
    await tester.answer();
    await tester.pump(const Duration(seconds: 1));
    expect((service.asked.lastWhere((a) => a.path == '/v1/sessions').body! as Map)['born'], {
      'year': 1990,
      'month': 12,
    });
    expect(find.byType(TabNav), findsOneWidget);
  });

  testWidgets('a child who says the date is right is told, and gets no account', (tester) async {
    final service = _service();
    service.answers['POST /v1/sessions'] = (Asked request) => (request.body! as Map)['born'] == null
        ? FakeService.error(409, 'birth_date_needed')
        : FakeService.error(403, 'too_young');
    await tester._new(service);
    await tester.open();
    await tester.tapOn(_google);
    await tester.toBorn(year: '2015');
    // A slip would close the app for 30 days, so the bright answer is the one that keeps it open.
    expect(find.widgetWithText(BigButton, 'Change it'), findsOneWidget);
    await tester.tapOn(find.text('Yes, that is right'));
    expect(find.text('Brawno is for 16 and over'), findsOneWidget);
    expect(find.text('Close'), findsOneWidget);
    expect(find.byType(TabNav), findsNothing);
  });

  testWidgets('signing out leads to the sign-in page, which says the workouts are still here', (tester) async {
    final service = _service()..answers['DELETE /v1/sessions/current'] = (204, null);
    online = await signedIn(service);
    await tester.open();
    unawaited(
      Navigator.of(tester.element(find.byType(TabNav)))
          .push(MaterialPageRoute<void>(builder: (_) => const AccountPage())),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.answer();
    await tester.tapOn(find.text('Sign out'));
    expect(
      find.text('To train again you then sign in again, with internet. Your workouts stay on this phone.'),
      findsOneWidget,
    );
    await tester.tapOn(find.text('Stay signed in'));
    expect(online!.signedIn, isTrue);
    await tester.tapOn(find.text('Sign out'));
    await tester.tapOn(find.descendant(of: find.byType(BottomSheet), matching: find.text('Sign out')));
    expect(find.text('Signed out'), findsOneWidget);
    expect(find.text('What does Brawno keep?'), findsNothing);
    expect(find.textContaining('Your workouts are still on this phone'), findsOneWidget);
    expect(find.text('Save my workouts to a file'), findsOneWidget);
    expect(find.byType(AccountPage), findsNothing);
  });

  testWidgets('an ended session and no internet still open the app', (tester) async {
    online = await signedInOnce(FakeService()..offline = true);
    await tester.open();
    expect(find.byType(TabNav), findsOneWidget);
    expect(_google, findsNothing);
  });

  testWidgets('where the session has ended, the door in You says to sign in again', (tester) async {
    online = await signedInOnce(_service());
    await tester.show(const Scaffold(body: TrainWithOthers()));
    expect(find.text('Train with others'), findsNothing);
    await tester.tapOn(find.text('Sign in again'));
    expect(find.text('Sign in again'), findsWidgets);
    expect(find.text('Continue with Google'), findsOneWidget);
  });

  testWidgets('a file saved on this page comes back on a fresh install, before signing in', (tester) async {
    await tester.done(await tester.workoutOf('Push', bench), 0);
    final send = sendFile, folder = documentsFolder, pick = pickFile;
    String? file;
    sendFile = (name, text) async => file = text;
    pickFile = ({required maxBytes}) async => file;
    final temp = await tester.runAsync(() => Directory.systemTemp.createTemp('gate'));
    documentsFolder = () async => temp!;
    addTearDown(() {
      sendFile = send;
      documentsFolder = folder;
      pickFile = pick;
    });

    /// Each step of reading and writing a real file needs a turn of its own.
    Future<void> turns() async {
      for (var i = 0; i < 25; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }
      await tester.answer();
    }

    await tester._new(_service());
    await tester.open();
    await tester.tapOn(find.text('Save my workouts to a file'));
    await turns();
    expect(file, isNotNull);

    // Another phone: nothing on it.
    await tester.pumpWidget(const SizedBox());
    await tester.core(() async {
      for (final w in await store.workouts(limit: 10)) {
        await store.deleteWorkout(id: w.id);
      }
      for (final r in await store.routines()) {
        await store.deleteRoutine(id: r.id);
      }
    });
    settings.value = settings.value.change(welcomed: false);
    await tester._new(_service());
    await tester.open();
    await tester.tapOn(find.text('I used Brawno before'));
    await tester.tapOn(find.text('Choose a file'));
    await turns();
    await tester.tapOn(find.text('Restore'));
    await turns();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('One step first'), findsOneWidget);
    await tester.tapOn(_google);
    expect(find.byType(TabNav), findsOneWidget);
    expect(await tester.core(() async => (await store.workouts(limit: 10)).length), 1);
  });

  testWidgets('a running workout does not open over the sign-in page, and opens after it', (tester) async {
    final routine = await tester.workoutOf('Push', bench);
    await tester.core(() async {
      await store.startWorkout(routineId: routine, nowMs: clock);
      await live.load();
    });
    await tester._new(_service());
    await tester.open();
    expect(find.text('One step first'), findsNothing, reason: 'nothing is finished yet');
    expect(find.text('Welcome back'), findsOneWidget);
    await tester.tapOn(_google);
    await tester.answer();
    expect(find.byType(TabNav), findsNothing, reason: 'the workout is back');
    expect(live.workout, isNotNull);
  });

  testWidgets('someone with no profile is only counted: one request a week', (tester) async {
    final service = _service()..answers['GET /v1/me'] = FakeService.me(name: '', handle: null);
    await tester._new(service);
    await tester.open();
    await tester.tapOn(_google);
    expect(service.requests.where((r) => r == 'POST /v1/me/opened'), hasLength(1));

    // Opened again another day of the same week.
    final vault = online!.vault as FakeVault;
    await tester.pumpWidget(const SizedBox());
    await tester._new(service, vault: vault);
    service.asked.clear();
    await tester.open();
    expect(service.requests, isEmpty);
  });

  testWidgets('Google\'s button is its own target, also where it scrolls with the page', (tester) async {
    await tester.done(await tester.workoutOf('Push', bench), 0);
    await tester._new(_service(), google: FakeGoogle()..fails = PlatformException(code: 'no_google'));
    await tester.open(textScale: 2, size: const Size(320, 568));
    await tester.tapOn(_google);
    expect(find.text('This phone cannot sign in with Google'), findsOneWidget);
  });

  for (final (name, fails) in [('the page', null), ('no internet', null), ('no account', 'no_account')]) {
    for (final dark in [true, false]) {
      testWidgets('$name fits large words on a small phone (${dark ? 'dark' : 'light'})', (tester) async {
        final google = FakeGoogle()..fails = fails == null ? null : PlatformException(code: fails);
        await tester._new(_service()..offline = name == 'no internet', google: google);
        await tester.open(textScale: 2, dark: dark, size: const Size(320, 568));
        if (name != 'the page') await tester.tapOn(_google);
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      });
    }
  }
}
