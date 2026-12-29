import 'dart:convert';

import 'package:fit_app/app.dart';
import 'package:fit_app/main.dart';
import 'package:fit_app/plans/plan_page.dart';
import 'package:fit_app/plans/plan_row.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/plans/share_page.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' as core;
import 'package:fit_app/ui/files.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/live_page.dart';
import 'package:fit_app/workout/routine_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'live_support.dart';
import 'support.dart';

const _channel = MethodChannel('files');

const _friends = '''{"format":1,"title":"From Ana","author":"Ana","about":"Short and hard.","place":"none","days":2,
 "routines":[{"name":"Floor","exercises":[{"id":"push-up","sets":[{"count":3,"reps":[5,10],"rest":60}]}]}]}''';

/// Stands in for Android: what the share sheet got, and what the picker and other apps hand over.
class _Phone {
  final shared = <Map<Object?, Object?>>[];
  String? picked;
  String? received;
  PlatformException? failure;

  void listen(WidgetTester tester) {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      if (failure case final e?) throw e;
      switch (call.method) {
        case 'share':
          shared.add(call.arguments as Map<Object?, Object?>);
        case 'open':
          return picked;
        case 'takeReceived':
          final once = received;
          received = null;
          return once;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
  }

  /// Android says a file has arrived while the app runs.
  Future<void> send(WidgetTester tester, String json) async {
    received = json;
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      _channel.name,
      const StandardMethodCodec().encodeMethodCall(const MethodCall('received')),
      (_) {},
    );
    await tester.settle();
  }
}

extension on WidgetTester {
  Future<T> ask<T>(Future<T> Function() call) async => (await runAsync(call)) as T;

  Future<List<String>> names() async => [for (final r in await ask(store.routines)) r.name];

  Future<void> settle() async {
    await answer();
    await pump(const Duration(seconds: 1));
    await answer();
  }

  Future<void> hit(Finder finder) async {
    await ensureVisible(finder);
    await pump();
    await tap(finder);
    await settle();
  }

  /// Lets the core and the assets answer until [finder] is there.
  Future<void> until(Finder finder) async {
    for (var i = 0; i < 20 && finder.evaluate().isEmpty; i++) {
      await answer();
    }
    expect(finder, findsWidgets);
    await settle();
  }

  /// Scrolls the page on top down to [finder].
  Future<void> reach(Finder finder, {double by = 200}) async {
    await scrollUntilVisible(finder, by, scrollable: _page, maxScrolls: 100);
    await settle();
  }

  /// The app as someone past the welcome finds it.
  Future<void> openApp({double textScale = 1, bool dark = true, bool welcomed = true}) async {
    if (welcomed) {
      await ask(() => store.saveSettings(settings: settings.value.change(welcomed: true)));
      await ask(reloadSettings);
    }
    await show(const Shell(), textScale: textScale, dark: dark);
  }

  Future<void> toPlans() async {
    await hit(find.text('Library'));
    await hit(find.text('Plans'));
    await until(find.text('Open a plan file'));
  }
}

/// The list that scrolls up and down on the page on top.
Finder get _page => find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first;

core.Routine _routine(String name, {String exercise = 'push-up'}) => core.Routine(
  id: 0,
  name: name,
  exercises: [
    core.RoutineExercise(
      exerciseId: exercise,
      notes: '',
      sets: [planned(reps: 8, grams: 20000)],
      alternatives: const [],
    ),
  ],
);

/// A source with plans for some numbers of days only.
class _Some implements Plans {
  _Some(this.days);
  final List<int> days;

  @override
  Future<PlanResults> find(PlanFilter filter, {int from = 0, int limit = 20}) async => (
    plans: [
      for (final d in days)
        if (d == filter.days)
          PlanCard(
            id: '$d',
            title: '$d',
            place: filter.place!,
            days: d,
            minutes: 30,
            moving: const [],
            open: () => throw UnimplementedError(),
          ),
    ],
    more: false,
  );
}

void main() {
  useLiveModel();
  late _Phone phone;
  setUp(() {
    rootBundle.clear();
    phone = _Phone();
  });

  test('with no plan for the days asked, the nearest days are offered, fewer first', () async {
    for (final (have, wanted, shown) in [
      ([3, 4], 4, 4),
      ([2, 4], 3, 2),
      ([1, 5], 4, 5),
      ([2], 6, 2),
      ([6], 1, 6),
    ]) {
      final found = await plansFor(_Some(have), core.Place.gym, wanted);
      expect((found.days, found.plans.single.days), (shown, shown), reason: '$have, $wanted');
    }
    expect((await plansFor(_Some([]), core.Place.none, 3)).plans, isEmpty);
  });

  test('a file name is readable and safe', () {
    expect(fileName('Upper body, 3 days'), 'Upper body 3 days.json');
    expect(fileName('../../etc/passwd'), 'etc passwd.json');
    expect(fileName('  ?*:|  '), 'Plan.json');
    expect(fileName('Ganzkörper für Anfänger'), 'Ganzkörper für Anfänger.json');
    expect(fileName('a' * 200), '${'a' * 50}.json');
    expect(utf8.encode(fileName('💪' * 80)).length, lessThanOrEqualTo(255));
  });

  testWidgets('the shipped plans are a choice for every place and number of days', (tester) async {
    final source = ShippedPlans();
    for (final place in core.Place.values) {
      for (final (days, least) in [(1, 1), (2, 3), (3, 3), (4, 3), (5, 2), (6, 2)]) {
        final found = await tester.ask(() => source.find((place: place, days: days)));
        expect(found.plans.length, greaterThanOrEqualTo(least), reason: '$place $days');
        for (final card in found.plans) {
          expect((card.place, card.days), (place, days));
          expect(card.moving, isNotEmpty);
          expect(card.minutes, greaterThan(0));
        }
      }
    }

    // Pages do not overlap and together hold everything.
    final all = (await tester.ask(() => source.find((place: null, days: null), limit: 1000))).plans;
    final pages = <String>[];
    var more = true;
    while (more) {
      final page = await tester.ask(() => source.find((place: null, days: null), from: pages.length, limit: 7));
      pages.addAll(page.plans.map((p) => p.id));
      more = page.more;
    }
    expect(pages, all.map((p) => p.id));
    expect(all.first.place, core.Place.gym);
    expect(all.first.title, 'One full body day at the gym');
  });

  testWidgets('the Library lists plans, narrows them and adds one, ending on the Workout tab', (tester) async {
    await tester.openApp();
    expect(find.byType(PlanRow), findsNothing);
    await tester.toPlans();
    expect(find.text('One full body day at the gym'), findsOneWidget);
    expect(find.text('Gym, 1 day a week, about 40 min'), findsOneWidget);

    // The end of the list is reached, page after page.
    await tester.reach(find.text('Six short sessions without equipment'), by: 600);
    await tester.reach(find.text('No equipment'), by: -600);

    await tester.hit(find.text('No equipment'));
    await tester.hit(find.text('2 days'));
    await tester.until(find.text('Harder full body without equipment, 2 days'));
    expect(find.text('2 days a week, about 45 min'), findsOneWidget, reason: 'the chosen place is not repeated');
    expect(find.textContaining('at the gym'), findsNothing);

    await tester.hit(find.text('Harder full body without equipment, 2 days'));
    await tester.until(find.text('Use this plan'));
    expect(find.text('By Brawno'), findsOneWidget);
    expect(find.text('2 days a week without equipment, about 45 min'), findsOneWidget);
    await tester.reach(find.text('Cossack Squat'));
    expect(find.text('4 sets of 5 to 8'), findsOneWidget);
    expect(await tester.names(), isEmpty);

    await tester.hit(find.text('Use this plan'));
    await tester.until(find.text('Start Harder A'));
    expect(await tester.names(), ['Harder A', 'Harder B']);
    expect(homeTab.value, 0);
  });

  testWidgets('a picked plan file is shown first and saved only when used', (tester) async {
    phone.listen(tester);
    await tester.openApp();
    await tester.toPlans();

    await tester.hit(find.text('Open a plan file')); // picks nothing
    expect(find.byType(PlanPage), findsNothing);
    expect(find.byType(SnackBar), findsNothing);

    phone.picked = _friends;
    await tester.hit(find.text('Open a plan file'));
    await tester.until(find.text('Use this plan'));
    for (final words in ['From Ana', 'By Ana', 'Short and hard.', 'Floor', 'Push Up', '3 sets of 5 to 10']) {
      await tester.reach(find.text(words));
    }
    expect(await tester.names(), isEmpty);

    await tester.hit(find.text('Use this plan'));
    await tester.until(find.text('Start Floor'));
    expect(await tester.names(), ['Floor']);
  });

  testWidgets('a bad file says why and saves nothing', (tester) async {
    phone.listen(tester);
    await tester.openApp();
    await tester.toPlans();
    for (final (file, why) in [
      ('hello', 'not valid'),
      (_friends.replaceFirst('"format":1', '"format":9'), 'newer version'),
      (_friends.replaceFirst('push-up', 'moon-walk'), 'moon-walk'),
    ]) {
      phone.picked = file;
      await tester.hit(find.text('Open a plan file'));
      expect(find.textContaining(why), findsOneWidget, reason: why);
      expect(find.byType(PlanPage), findsNothing);
      ScaffoldMessenger.of(tester.element(find.byType(PlanRow).first)).removeCurrentSnackBar();
      await tester.settle();
    }

    phone.failure = PlatformException(code: 'large', message: 'This file is too large');
    await tester.hit(find.text('Open a plan file'));
    expect(find.text('This file is too large'), findsOneWidget);
    expect(await tester.names(), isEmpty);
  });

  testWidgets('a file that starts the app is shown over the welcome, and using it ends the welcome', (tester) async {
    phone
      ..listen(tester)
      ..received = _friends;
    await tester.openApp(welcomed: false);
    await tester.until(find.text('Use this plan'));
    await tester.hit(find.text('Use this plan'));
    await tester.until(find.byType(TabNav));
    expect(await tester.names(), ['Floor']);
    expect(find.text('Start training'), findsNothing);
  });

  testWidgets('a file that arrives during a workout leaves the workout running', (tester) async {
    phone.listen(tester);
    await tester.ask(
      () => saveRoutine([
        item(bench, [planned(reps: 8)]),
      ], name: 'Mine'),
    );
    await tester.openApp();
    await tester.hit(find.text('Start Mine'));
    await tester.until(find.byType(LivePage));

    await phone.send(tester, _friends);
    await tester.until(find.text('Use this plan'));
    await tester.hit(find.text('Use this plan'));
    await tester.until(find.text('Added to your routines.'));
    expect(find.byType(PlanPage), findsNothing);
    expect(find.byType(LivePage), findsOneWidget);
    expect(await tester.names(), ['Mine', 'Floor']);
    expect((await tester.ask(store.activeWorkout))?.name, 'Mine');
  });

  testWidgets('one routine or several are shared, without weights', (tester) async {
    phone.listen(tester);
    final first = await tester.ask(() => store.saveRoutine(routine: _routine('Push day')));
    await tester.ask(() => store.saveRoutine(routine: _routine('Legs', exercise: 'bodyweight-squat')));
    await tester.show(RoutinePage(first));
    await tester.reach(find.text('Share'));
    await tester.hit(find.text('Share'));
    await tester.until(find.text('Share plan file'));
    expect(find.text('Share Push day'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Push day'), findsOneWidget);

    await tester.hit(find.text('Share plan file'));
    expect(phone.shared.single['name'], 'Push day.json');
    var plan = jsonDecode(phone.shared.single['text']! as String) as Map<String, dynamic>;
    expect((plan['title'], plan['days'], plan['place']), ('Push day', 1, 'gym'));
    expect(plan.containsKey('about'), isFalse);
    expect((plan['routines'] as List).map((r) => (r as Map)['name']), ['Push day']);
    expect(phone.shared.single['text'], isNot(contains('weight')));
    expect(find.text('Your weights and history are not shared.'), findsOneWidget);

    // The second routine joins: the title and days follow until they are chosen.
    await tester.reach(find.text('Legs'));
    await tester.hit(find.text('Legs'));
    await tester.reach(find.text('Share your routines'), by: -200);
    await tester.reach(find.widgetWithText(TextField, 'My routines'));
    await tester.enterText(find.widgetWithText(TextField, 'My routines'), 'Week: A/B');
    await tester.reach(find.text('No equipment'));
    await tester.enterText(find.byType(TextField).last, 'For beginners');
    await tester.hit(find.text('No equipment'));
    await tester.hit(find.text('Share plan file'));
    expect(phone.shared.last['name'], 'Week A B.json');
    plan = jsonDecode(phone.shared.last['text']! as String) as Map<String, dynamic>;
    expect((plan['title'], plan['days'], plan['place'], plan['about']), ('Week: A/B', 2, 'none', 'For beginners'));
    expect(plan['routines'], hasLength(2));
    // What was sent opens again.
    await tester.ask(() => store.readPlan(json: phone.shared.last['text']! as String));
  });

  testWidgets('a plan that cannot be shared says why', (tester) async {
    phone.listen(tester);
    await tester.ask(() => store.saveRoutine(routine: _routine('Push day')));
    await tester.show(const SharePage());
    await tester.until(find.text('Share plan file'));
    await tester.reach(find.byType(TextField).first);
    await tester.enterText(find.byType(TextField).first, ' ');
    await tester.hit(find.text('Share plan file'));
    expect(find.textContaining('title is missing'), findsOneWidget);
    expect(phone.shared, isEmpty);

    await tester.enterText(find.byType(TextField).first, 'Push');
    phone.failure = PlatformException(code: 'share', message: 'No app can take this file');
    await tester.hit(find.text('Share plan file'));
    expect(find.text('No app can take this file'), findsOneWidget);
  });

  testWidgets('with no routine there is nothing to share', (tester) async {
    await tester.show(const SharePage());
    expect(find.text('There is no routine to share yet. Make one first.'), findsOneWidget);
    expect(find.byType(MainButton), findsNothing);
  });

  for (final dark in [true, false]) {
    testWidgets('plans, one plan and sharing fit 320 px with text at 200% (dark: $dark)', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.ask(() => store.saveRoutine(routine: _routine('Push day')));
      await tester.ask(() => store.saveRoutine(routine: _routine('Legs')));
      await tester.openApp(textScale: 2, dark: dark);
      tester.view.physicalSize = const Size(320, 640);
      await tester.pump();
      await tester.toPlans();
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

      await tester.reach(find.text('One full body day at the gym'));
      await tester.hit(find.text('One full body day at the gym'));
      await tester.until(find.text('Use this plan'));
      await tester.drag(_page, const Offset(0, -500));
      await tester.settle();
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

      await tester.hit(find.text('Back'));
      await tester.hit(find.text('Share yours'));
      await tester.until(find.text('Share plan file'));
      for (var i = 0; i < 6; i++) {
        await tester.drag(_page, const Offset(0, -300));
        await tester.settle();
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      }
      semantics.dispose();
    });
  }
}
