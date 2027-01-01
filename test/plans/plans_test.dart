import 'dart:async';

import 'package:fit_app/src/rust/third_party/fit_core/model.dart' show Section;

import 'dart:convert';
import 'dart:io';

import 'package:fit_app/app.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/main.dart';
import 'package:fit_app/plans/plan_page.dart';
import 'package:fit_app/plans/plan_row.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/plans/wording.dart';
import 'package:fit_app/plans/paged_plans.dart';
import 'package:fit_app/plans/share_page.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' as core;
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/files.dart';
import 'package:fit_app/week/today_page.dart';
import 'package:fit_app/workout/live_page.dart';
import 'package:fit_app/workout/routine_editor.dart';
import 'package:fit_app/workout/routine_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:fit_app/week/week.dart';

import '../live_support.dart';
import '../support.dart';

const _channel = MethodChannel('files');

const _friends = '''{"format":1,"title":"From Ana","author":"Ana","about":"Short and hard.","place":"none","days":1,
 "routines":[{"name":"Floor","exercises":[{"id":"push-up","sets":[{"count":3,"reps":[5,10],"rest":60}]}]}]}''';

const _friendsWeek = '''{"format":1,"title":"Ana twice","author":"Ana","place":"none","days":2,
 "week":[null,0,null,null,null,1,null],
 "routines":[{"name":"Floor","exercises":[{"id":"push-up","sets":[{"count":3,"reps":[5,10],"rest":60}]}]},
  {"name":"Legs at home","exercises":[{"id":"bodyweight-squat","sets":[{"count":3,"reps":[8,10],"rest":60}]}]}]}''';

/// Stands in for Android: what the share sheet got, and what the picker and other apps hand over.
class _Phone {
  final shared = <Map<Object?, Object?>>[];
  String? picked;
  String? received;
  PlatformException? failure;

  /// How large a file the app was ready to take, each time it asked for one.
  final limits = <Object?>[];

  void listen(WidgetTester tester) {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      if (failure case final e?) throw e;
      if (call.arguments case {'maxBytes': final limit}) limits.add(limit);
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
    // The end of a long page is not built until it is scrolled to.
    if (finder.evaluate().isEmpty) await reach(finder);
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
    await hit(find.descendant(of: find.byType(TabNav), matching: find.text('Plans')));
    // The rest of the tab may be below the fold.
    await until(find.byType(CustomScrollView));
  }

  /// "Find a plan", with or without a plan in use.
  Future<void> toFind() async {
    await toPlans();
    final other = find.text('Find a plan');
    if (other.evaluate().isEmpty) await reach(other);
    await hit(other);
    for (var i = 0; i < 20 && find.byType(PlanRow).evaluate().isEmpty; i++) {
      await answer();
    }
    await until(find.byType(PlanRow));
  }

  Future<void> toSingle() async {
    await toPlans();
    if (find.text('A single workout').evaluate().isEmpty) await reach(find.text('A single workout'));
    await hit(find.text('A single workout'));
    await until(find.byType(WorkoutRow));
  }
}

/// The list that scrolls up and down on the page on top.
Finder get _page => find
    .descendant(
      of: find.byWidgetPredicate((w) => w is ListView || w is CustomScrollView),
      matching: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down),
    )
    .first;

core.Routine _routine(String name, {String exercise = 'push-up'}) => core.Routine(
  id: 0,
  name: name,
  exercises: [
    core.RoutineExercise(
      section: Section.workout,
      exerciseId: exercise,
      notes: '',
      sets: [planned(reps: 8, grams: 20000)],
      alternatives: const [],
    ),
  ],
);

PlanCard _fake(String id, String title, {core.Place place = core.Place.gym, int days = 3}) => PlanCard(
  id: id,
  title: title,
  author: '',
  place: place,
  week: [for (var day = 0; day < 7; day++) day < days],
  days: days,
  oneDay: false,
  minutes: 30,
  muscles: 'Chest',
  groups: const {},
  open: () => throw UnimplementedError(),
);

/// A list whose filter the test changes.
class _Filtered extends StatelessWidget {
  const _Filtered(this.filter);
  final ValueNotifier<PlanFilter> filter;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: ValueListenableBuilder(
      valueListenable: filter,
      builder: (context, filter, _) => PagedPlans(filter: filter, row: PlanRow.new),
    ),
  );
}

/// An online list of 200 plans that answers only when told to. Each page starts with the last plan
/// of the page before, as happens when a list grows while it is read.
class _Many implements Plans {
  final asked = <(PlanFilter, String?)>[];
  final _waiting = <Completer<void>>[];

  int get unanswered => _waiting.where((c) => !c.isCompleted).length;

  void answer(int request) => _waiting[request].complete();
  void fail(int request) => _waiting[request].completeError(StateError('No connection'));

  @override
  Future<PlanResults> find(PlanFilter filter, {String? after, int limit = 20}) async {
    asked.add((filter, after));
    final gate = Completer<void>();
    _waiting.add(gate);
    await gate.future;
    final all = [
      for (var i = 0; i < 200; i++)
        if (filter.days == null || i.isOdd) i,
    ];
    final from = after == null ? 0 : all.indexOf(int.parse(after));
    final page = all.skip(from).take(limit).toList();
    return (
      plans: [for (final i in page) _fake('$i', 'Plan $i')],
      next: from + limit < all.length ? '${page.last}' : null,
    );
  }
}

void main() {
  useLiveModel();
  late _Phone phone;
  setUp(() {
    rootBundle.clear();
    homeTab.value = 0;
    phone = _Phone();
  });

  testWidgets('every answer gets the plan of the table, with its words', (tester) async {
    String asked(int days) => 'You asked for $days days.';
    String start(int days, int got) => '${asked(days)} For the start, $got is the most we have.';
    String? gym(int days, int got, String who) =>
        days == got ? 'For the gym, $days days a week, $who.' : start(days, got);
    const lifting = 'you already lift', fresh = 'new to weights';
    final gentle = [
      for (var days = 2; days <= 6; days++)
        (
          'Gentle start, 3 days',
          days == 3
              ? 'Slow and steady. A chair and a wall are enough, at the gym or at home.'
              : '${asked(days)} This plan has 3, with a day of rest in between.',
        ),
    ];
    final dumbbells = [
      for (var days = 2; days <= 5; days++) ('At home with dumbbells, $days days', null),
      ('At home with dumbbells, 5 days', '${asked(6)} With dumbbells, 5 is the most we have.'),
    ];
    // Someone new gets no more than the three full body days.
    final newAtHome = [
      for (var days = 2; days <= 3; days++) ('At home with dumbbells, $days days', null),
      for (var days = 4; days <= 6; days++) ('At home with dumbbells, 3 days', start(days, 3)),
    ];
    final none = [
      for (var days = 2; days <= 4; days++) ('No equipment, $days days', null),
      ('No equipment, 4 days', '${asked(5)} Without equipment, 4 is the most we have.'),
      ('No equipment, 4 days', '${asked(6)} Without equipment, 4 is the most we have.'),
    ];
    final table = {
      (core.Place.gym, Start.newToIt): [
        for (final (days, got) in [(2, 2), (3, 3), (4, 4), (5, 4), (6, 4)])
          ('New to the gym, $got days', gym(days, got, fresh)),
      ],
      (core.Place.gym, Start.lifts): [
        for (var days = 2; days <= 6; days++) ('Already lifting, $days days', gym(days, days, lifting)),
      ],
      (core.Place.gym, Start.gently): gentle,
      (core.Place.dumbbells, Start.newToIt): newAtHome,
      (core.Place.dumbbells, Start.lifts): dumbbells,
      (core.Place.dumbbells, Start.gently): gentle,
      (core.Place.none, Start.newToIt): none,
      (core.Place.none, Start.lifts): none,
      (core.Place.none, Start.gently): gentle,
    };
    expect(table.length, core.Place.values.length * Start.values.length);
    for (final MapEntry(key: (place, start), value: row) in table.entries) {
      for (var days = 2; days <= 6; days++) {
        final card = await tester.ask(() => offeredWeek(place, days, start));
        final why = offerReason(place, days, start, card.days);
        expect((card.title, why), row[days - 2], reason: '$place $days $start');
        expect(card.oneDay, isFalse);
        // Nobody who is new or goes gently is given a plan made for those who lift.
        if (start == Start.gently) expect(card.id, gentleFile);
        if (place == core.Place.gym && start == Start.newToIt) expect(card.id, endsWith('-start.json'));
        if (start == Start.newToIt) {
          final plan = await tester.ask(card.open);
          expect(forLifters(plan), isNull, reason: card.title);
          if (place == core.Place.dumbbells) expect(card.days, lessThanOrEqualTo(3));
        }
      }
    }
  });

  testWidgets('what else is offered to someone new or gentle has the gentler plans first', (tester) async {
    Future<List<(String, String?)>> others(core.Place place, int days, Start start) async {
      final shown = await tester.ask(() => offeredWeek(place, days, start));
      return [
        for (final card in await tester.ask(() => otherWeeks(place, shown, start)))
          (card.title, forLifters(await tester.ask(card.open))),
      ];
    }

    const lift = 'For people who already lift.';
    const basics = 'For people who know the basic lifts.';
    expect(await others(core.Place.gym, 3, Start.newToIt), [
      ('Gentle start, 3 days', null),
      ('Already lifting, 3 days', lift),
      ('Glutes and legs, 3 days', basics),
    ]);
    expect(await others(core.Place.gym, 3, Start.gently), [
      ('New to the gym, 3 days', null),
      ('Already lifting, 3 days', lift),
      ('Glutes and legs, 3 days', basics),
    ]);
    // It is the plans that say it, each in its own words: every one at the gym that is not a start.
    for (final card in (await tester.ask(() => ShippedPlans().find(planFilter(place: core.Place.gym)))).plans) {
      expect(forLifters(await tester.ask(card.open)) == null, card.id.endsWith('-start.json'), reason: card.title);
    }
  });

  test('a file name is readable and safe', () {
    expect(fileName('Upper body, 3 days'), 'Upper body 3 days.json');
    expect(fileName('../../etc/passwd'), 'etc passwd.json');
    expect(fileName('  ?*:|  '), 'Plan.json');
    expect(fileName('Ganzkörper für Anfänger'), 'Ganzkörper für Anfänger.json');
    expect(fileName('a' * 200), '${'a' * 50}.json');
    expect(utf8.encode(fileName('💪' * 80)).length, lessThanOrEqualTo(255));
  });

  testWidgets('the shipped plans are a choice for every place, week and one day', (tester) async {
    final source = ShippedPlans();
    Future<List<PlanCard>> all(PlanFilter filter) async =>
        (await tester.ask(() => source.find(filter, limit: 1000))).plans;
    // Every week has as many days as it says, each with a workout.
    for (final card in await all(planFilter())) {
      expect(card.week.where((on) => on).length, card.days, reason: card.title);
    }

    // Every session is as long as a visit can be, warm-up and stretch counted.
    final singles = await all(planFilter(oneDay: true));
    for (final card in [...await all(planFilter()), ...singles]) {
      final plan = await tester.ask(card.open);
      final exercises = await tester.ask(
        () => exercisesById([
          for (final r in plan.routines)
            for (final e in r.exercises) e.exerciseId,
        ]),
      );
      // A move whose note says to do it on each side counts both in the minutes.
      for (final r in plan.routines) {
        for (final e in r.exercises.where(
          (e) => RegExp('each (side|leg|arm)', caseSensitive: false).hasMatch(e.notes),
        )) {
          expect(isOneSided(e.exerciseId), isTrue, reason: '${card.title}: ${e.exerciseId}');
        }
      }
      for (final routine in plan.routines) {
        final most = card.place == core.Place.gym ? 75 : 55;
        expect(routineMinutes(routine, exercises), inInclusiveRange(15, most), reason: '${card.title} ${routine.name}');
      }
    }

    // A title that says how long it takes agrees with the app's estimate.
    final timed = RegExp(r'(\d+) min$');
    final said = [
      for (final card in singles)
        if (timed.firstMatch(card.title) case final match?) (card.title, int.parse(match[1]!), card.minutes),
    ];
    expect(said.length, singles.length);
    for (final (title, words, estimate) in said) {
      expect(estimate, words, reason: title);
    }
    expect((singles.first.place, singles.first.title), (core.Place.gym, 'Gym once a week, 45 min'));
    for (final place in core.Place.values) {
      expect(singles.where((p) => p.place == place), isNotEmpty, reason: '$place');
    }

    // Muscle and time narrow the one-day workouts.
    final chest = await all(planFilter(oneDay: true, muscle: 'Chest'));
    expect(chest, isNotEmpty);
    expect(chest.length, lessThan(singles.length));
    expect(chest.every((p) => p.groups.contains('Chest')), isTrue);
    final short = await all(planFilter(oneDay: true, minutes: 20));
    expect(short, isNotEmpty);
    expect(short.every((p) => p.minutes <= 20), isTrue);

    // Pages do not overlap and together hold everything.
    final pages = <String>[];
    String? after;
    do {
      final page = await tester.ask(() => source.find(planFilter(oneDay: true), after: after, limit: 7));
      pages.addAll(page.plans.map((p) => p.id));
      after = page.next;
    } while (after != null);
    expect(pages, singles.map((p) => p.id));
  });

  testWidgets('200 plans come a page at a time, each once, through slow and failing answers', (tester) async {
    final source = _Many();
    final shipped = plans;
    plans = source;
    addTearDown(() => plans = shipped);
    await tester.show(_Filtered(ValueNotifier(planFilter())));

    ScrollPosition position() => tester.state<ScrollableState>(_page).position;
    Future<void> toEnd() async {
      // A lazy list only guesses how long it is, so it takes a few goes.
      for (var i = 0; i < 10; i++) {
        position().jumpTo(position().maxScrollExtent);
        await tester.pump();
      }
    }

    // A slow first page is asked for once, however long it takes.
    await tester.pump(const Duration(seconds: 5));
    expect(source.asked, [(planFilter(), null)]);
    source.answer(0);
    await tester.pump();
    await tester.pump();
    expect(find.text('Plan 0'), findsOneWidget);

    await toEnd();
    await tester.pump(const Duration(seconds: 5));
    await toEnd();
    expect(source.asked.length, 2);
    expect(source.asked[1].$2, '19');

    // It fails: the plans stay, the reason is below them, and nothing is retried unasked.
    source.fail(1);
    await tester.pump();
    await tester.pump();
    await toEnd();
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('No connection'), findsOneWidget);
    expect(find.text('Plan 19'), findsOneWidget);
    expect(source.asked.length, 2);

    await tester.tap(find.text('Try again'));
    await tester.pump();
    await tester.pump();
    expect(source.asked[2].$2, '19');
    final before = position().pixels;
    source.answer(2);
    await tester.pump();
    await tester.pump();
    expect(position().pixels, before, reason: 'the list stays where it was');
    expect(find.text('No connection'), findsNothing);

    for (var request = 3; ; request++) {
      await toEnd();
      if (request == source.asked.length) break;
      expect(source.unanswered, 1, reason: 'one at a time');
      source.answer(request);
      await tester.pump();
      await tester.pump();
    }

    // From the top down: every plan, once, in order.
    position().jumpTo(0);
    await tester.pump();
    final titles = <String>{};
    while (true) {
      final shown = tester.widgetList<PlanRow>(find.byType(PlanRow)).map((r) => r.plan.title).toList();
      expect(shown.toSet().length, shown.length);
      titles.addAll(shown);
      if (position().pixels >= position().maxScrollExtent) break;
      position().jumpTo(position().pixels + 200);
      await tester.pump();
    }
    expect(titles.toList(), [for (var i = 0; i < 200; i++) 'Plan $i']);
    final delegate = tester.widget<ListView>(find.byType(ListView)).childrenDelegate;
    expect(delegate.estimatedChildCount, 200 + 1);
  });

  testWidgets('an answer to a filter that has changed is thrown away', (tester) async {
    final source = _Many();
    final shipped = plans;
    plans = source;
    addTearDown(() => plans = shipped);
    final filter = ValueNotifier(planFilter());
    await tester.show(_Filtered(filter));

    filter.value = planFilter(days: 3);
    await tester.pump();
    expect(source.asked.last, (planFilter(days: 3), null));
    source.answer(0); // late, and for the old filter
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(PlanRow), findsNothing);
    expect(source.asked.length, 2, reason: 'the new one is still the only one waited for');

    source.answer(1);
    await tester.pump();
    await tester.pump();
    expect(find.text('Plan 1'), findsOneWidget);
    expect(find.text('Plan 0'), findsNothing);
  });

  testWidgets('a filter of the single workouts is taken off by choosing any', (tester) async {
    await tester.openApp();
    await tester.toPlans();
    await tester.hit(find.text('A single workout'));
    for (final (any, one) in [('Any muscle', 'Chest'), ('Any place', 'No equipment')]) {
      await tester.hit(find.text(any));
      await tester.hit(find.text(one).last);
      await tester.hit(find.text(one).first);
      await tester.hit(find.text(any));
      expect(find.text(any), findsOneWidget);
    }
  });

  testWidgets('a week is filtered, looked through and used, ending on Today', (tester) async {
    await tester.openApp();
    await tester.toFind();

    await tester.hit(find.text('Any place'));
    await tester.hit(find.text('No equipment'));
    await tester.hit(find.text('Any days'));
    await tester.hit(find.text('2 days'));
    await tester.until(find.text(held('No equipment, 2 days')));
    final row = tester.widget<PlanRow>(find.byType(PlanRow));
    expect(row.showPlace, isFalse, reason: 'the chosen place is not repeated');
    expect(find.textContaining(RegExp(r'^\d+ min$')), findsOneWidget);

    await tester.hit(find.text(held('No equipment, 2 days')));
    await tester.until(find.text('Use this plan'));
    expect(find.text('By Brawno'), findsNothing);
    expect(find.text('Send it'), findsOneWidget);
    expect(find.text('Other plans'), findsNothing, reason: 'only at the first start');
    expect(find.text('Want it gentler?'), findsNothing);
    expect(find.text('Pike push-up'), findsNothing);
    await tester.reach(find.text('Full body 2'));
    await tester.hit(find.text('Full body 2'));
    await tester.reach(find.text('Pike push-up'));
    expect(find.text('3 sets of 5 to 12'), findsWidgets);
    expect(await tester.names(), isEmpty);

    // No week yet, so there is nothing to compare with.
    await tester.hit(find.text('Use this plan'));
    await tester.until(find.byType(DayBars));
    expect(await tester.names(), ['Full body 1', 'Full body 2']);
    expect((await tester.ask(store.weeks)).single.active, isTrue);
    expect(homeTab.value, HomeTab.today.index);
  });

  testWidgets('a plan that replaces one says what starts and what is kept', (tester) async {
    await tester.openApp();
    await tester.ask(() async {
      final id = await store.saveRoutine(routine: _routine('Mine'));
      final week = await store.saveWeek(
        week: core.Week(id: 0, name: 'Old', days: [id, null, null, null, null, null, null], active: false),
        todayDate: '2026-12-28',
      );
      await store.useWeek(id: week, todayDate: '2026-12-28');
    });
    phone
      ..picked = _friendsWeek
      ..listen(tester);
    await tester.toPlans();
    await tester.hit(find.text('Open a plan file'));
    await tester.until(find.text('Use this plan'));

    await tester.hit(find.text('Use this plan'));
    expect(find.text('Change your plan?'), findsOneWidget);
    expect(find.text('“Ana twice” starts today, on Tue and Sat.'), findsOneWidget);
    expect(find.text('“Old” is saved in Plans. What you did stays.'), findsOneWidget);
    expect(find.textContaining('single days'), findsNothing);
    await tester.hit(find.text('Not now'));
    expect((await tester.ask(store.weeks)).single.name, 'Old');
    expect(await tester.names(), ['Mine']);

    await tester.hit(find.text('Use this plan'));
    await tester.hit(find.text('Change it'));
    await tester.until(find.byType(DayBars));
    final weeks = await tester.ask(store.weeks);
    expect({for (final w in weeks) w.name: w.active}, {'Old': false, 'Ana twice': true});
    expect(await tester.names(), ['Mine', 'Floor', 'Legs at home']);
    // The days are the file's.
    final used = weeks.firstWhere((w) => w.active);
    expect(used.days.map((d) => d != null), [false, true, false, false, false, true, false]);
  });

  testWidgets('a one-day workout is saved, put on a day or started', (tester) async {
    await tester.openApp();
    await tester.toSingle();
    // The name says how long; the line under it does not say it again.
    for (final row in tester.widgetList<WorkoutRow>(find.byType(WorkoutRow))) {
      expect(row.plan.title, endsWith(' min'));
      expect(row.under, isNot(contains(' min')));
    }
    await tester.hit(find.text(held('Gym once a week, 45 min')));
    await tester.until(find.text('Start'));
    expect(find.textContaining(', about '), findsNothing);
    await tester.reach(find.text('Barbell bench press'));
    expect(await tester.names(), isEmpty);

    await tester.hit(find.text('Save'));
    expect(find.text('Saved. It is in Plans, under Your workouts.'), findsOneWidget);
    expect(await tester.names(), ['Full body at the gym']);

    // The note is above the buttons, so the next tap needs no wait.
    await tester.hit(find.text('Put on a day'));
    await tester.hit(find.text('Today'));
    await tester.until(find.byType(TodayPage));
    expect(await tester.names(), ['Full body at the gym'], reason: 'kept once');
    expect(find.byType(PlanPage), findsNothing);

    await tester.toSingle();
    await tester.hit(find.text(held('Gym once a week, 45 min')));
    await tester.until(find.text('Start'));
    await tester.hit(find.text('Start'));
    await tester.until(find.byType(LivePage));
    expect((await tester.ask(store.activeWorkout))?.name, 'Full body at the gym');
    expect(await tester.names(), ['Full body at the gym']);
  });

  testWidgets('a picked plan file is shown first and saved only when asked', (tester) async {
    phone.listen(tester);
    await tester.openApp();
    await tester.toPlans();

    await tester.hit(find.text('Open a plan file')); // picks nothing
    expect(find.byType(PlanPage), findsNothing);
    expect(find.byType(SnackBar), findsNothing);

    phone.picked = _friends;
    await tester.hit(find.text('Open a plan file'));
    await tester.until(find.text('Start'));
    for (final words in ['From Ana', 'By Ana', 'Short and hard.', 'Push up', '3 sets of 5 to 10']) {
      await tester.reach(find.text(words));
    }
    expect(await tester.names(), isEmpty);

    await tester.hit(find.text('Save'));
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
      ScaffoldMessenger.of(tester.element(find.byType(TabNav))).removeCurrentSnackBar();
      await tester.settle();
    }

    phone.failure = PlatformException(code: 'large', message: 'This file is too large');
    await tester.hit(find.text('Open a plan file'));
    expect(find.text('This file is too large'), findsOneWidget);
    expect(await tester.names(), isEmpty);
  });

  testWidgets('a backup picked or sent as a plan says where it belongs', (tester) async {
    phone.listen(tester);
    await tester.ask(() => store.saveRoutine(routine: _routine('Push day')));
    final backup = await tester.ask(() => store.writeBackup(nowMs: 1));
    await tester.openApp();
    await tester.toPlans();
    // Most backups are larger than any plan.
    phone.picked = backup + ' ' * planBytes;
    await tester.hit(find.text('Open a plan file'));
    expect(find.text('This is a backup. Open it in You, Backup.'), findsOneWidget);
    expect(find.byType(PlanPage), findsNothing);
    expect(phone.limits, everyElement(backupBytes));
    expect(await tester.names(), ['Push day']);
  });

  testWidgets('a file that starts the app is shown over the welcome, and using it ends the welcome', (tester) async {
    phone
      ..listen(tester)
      ..received = _friendsWeek;
    await tester.openApp(welcomed: false);
    await tester.until(find.text('Use this plan'));
    await tester.hit(find.text('Use this plan'));
    await tester.until(find.byType(TabNav));
    expect(await tester.names(), ['Floor', 'Legs at home']);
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
    // Without a week a routine is opened from Today, and started there.
    await tester.hit(find.text('Mine'));
    await tester.until(find.widgetWithText(BigButton, 'Start'));
    await tester.hit(find.widgetWithText(BigButton, 'Start'));
    await tester.until(find.byType(LivePage));

    await phone.send(tester, _friendsWeek);
    await tester.until(find.text('Use this plan'));
    await tester.hit(find.text('Use this plan'));
    await tester.until(find.text('Your new plan is on.'));
    expect(find.byType(PlanPage), findsNothing);
    expect(find.byType(LivePage), findsOneWidget);
    expect(await tester.names(), ['Mine', 'Floor', 'Legs at home']);
    expect((await tester.ask(store.activeWorkout))?.name, 'Mine');
  });

  testWidgets('one routine is shared without weights', (tester) async {
    phone.listen(tester);
    final first = await tester.ask(() => store.saveRoutine(routine: _routine('Push day')));
    await tester.ask(() => store.saveRoutine(routine: _routine('Legs', exercise: 'bodyweight-squat')));
    await tester.show(RoutinePage(first));
    await tester.reach(find.text('Send it'));
    await tester.hit(find.text('Send it'));
    await tester.until(find.text('Send as a file'));
    expect(find.text('Send Push day'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Push day'), findsOneWidget);
    expect(find.text('Legs'), findsNothing);

    await tester.reach(find.text('Where'));
    await tester.hit(find.text('Where'));
    await tester.hit(find.text('Gym'));
    await tester.hit(find.text('Send as a file'));
    expect(phone.shared.single['name'], 'Push day.json');
    final plan = jsonDecode(phone.shared.single['text']! as String) as Map<String, dynamic>;
    expect((plan['title'], plan['days'], plan['place']), ('Push day', 1, 'gym'));
    expect(plan.containsKey('about'), isFalse);
    expect((plan['routines'] as List).map((r) => (r as Map)['name']), ['Push day']);
    expect(phone.shared.single['text'], isNot(contains('weight')));
    expect(find.text('Your weights and what you did are not sent.'), findsOneWidget);
  });

  testWidgets('nobody is said to train at a gym without saying so', (tester) async {
    phone.listen(tester);
    await tester.ask(() => store.saveRoutine(routine: _routine('Push day')));
    final id = await tester.ask(() async => (await store.routines()).single.id);
    await tester.show(SharePage(routineId: id));
    await tester.until(find.text('Send as a file'));
    expect(find.text('Choose'), findsOneWidget);
    await tester.hit(find.text('Send as a file'));
    expect(find.text('First choose where it is done.'), findsOneWidget);
    expect(phone.shared, isEmpty);

    await tester.reach(find.text('Where'));
    await tester.hit(find.text('Where'));
    await tester.hit(find.text('Gym'));
    expect(find.text('First choose where it is done.'), findsNothing);
    await tester.hit(find.text('Send as a file'));
    expect(phone.shared, hasLength(1));
  });

  testWidgets('a week is shared with its days', (tester) async {
    phone.listen(tester);
    final id = await tester.ask(() async {
      final push = await store.saveRoutine(routine: _routine('Push day'));
      final legs = await store.saveRoutine(routine: _routine('Legs', exercise: 'bodyweight-squat'));
      return store.saveWeek(
        week: core.Week(id: 0, name: 'Mine', days: [push, null, legs, null, push, null, null], active: false),
        todayDate: '2026-12-28',
      );
    });
    await tester.show(SharePage(weekId: id));
    await tester.until(find.text('Send as a file'));
    await tester.reach(find.widgetWithText(TextField, 'Mine'));
    await tester.enterText(find.widgetWithText(TextField, 'Mine'), 'Week: A/B');
    await tester.enterText(find.byType(TextField).last, 'For beginners');
    await tester.reach(find.text('Where'));
    await tester.hit(find.text('Where'));
    await tester.hit(find.text('No equipment'));
    await tester.hit(find.text('Send as a file'));
    expect(phone.shared.single['name'], 'Week A B.json');
    final text = phone.shared.single['text']! as String;
    final plan = jsonDecode(text) as Map<String, dynamic>;
    expect((plan['title'], plan['days'], plan['place'], plan['about']), ('Week: A/B', 3, 'none', 'For beginners'));
    expect(plan['week'], [0, null, 1, null, 0, null, null]);
    expect(plan['routines'], hasLength(2));
    // What was sent opens again.
    await tester.ask(() => store.readPlan(json: text));
  });

  testWidgets('a plan that cannot be shared says why', (tester) async {
    phone.listen(tester);
    await tester.ask(() => store.saveRoutine(routine: _routine('Push day')));
    final id = await tester.ask(() async => (await store.routines()).single.id);
    await tester.show(SharePage(routineId: id));
    await tester.until(find.text('Send as a file'));
    await tester.reach(find.byType(TextField).first);
    await tester.enterText(find.byType(TextField).first, ' ');
    await tester.reach(find.text('Where'));
    await tester.hit(find.text('Where'));
    await tester.hit(find.text('Gym'));
    await tester.hit(find.text('Send as a file'));
    expect(find.textContaining('title is missing'), findsOneWidget);
    expect(phone.shared, isEmpty);

    await tester.enterText(find.byType(TextField).first, 'Push');
    phone.failure = PlatformException(code: 'share', message: 'No app can take this file');
    await tester.hit(find.text('Send as a file'));
    expect(find.text('No app can take this file'), findsOneWidget);
  });

  for (final dark in [true, false]) {
    testWidgets('the tab, finding a plan, a plan and a single workout fit 320 px at 200% (dark: $dark)', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.ask(() => store.saveRoutine(routine: _routine('Push day')));
      await tester.openApp(textScale: 2, dark: dark);
      tester.view.physicalSize = const Size(320, 640);
      await tester.pump();
      await tester.toPlans();
      Future<void> check() async {
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      }

      final tab = find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable)).first;
      await check();
      await tester.scrollUntilVisible(find.text('Open a plan file'), 200, scrollable: tab);
      await check();
      await tester.scrollUntilVisible(find.text('Find a plan'), -200, scrollable: tab);
      await tester.hit(find.text('Find a plan'));
      await tester.until(find.byType(PlanRow));
      await check();
      await tester.reach(find.byType(PlanRow).first);
      await tester.hit(find.descendant(of: find.byType(PlanRow).first, matching: find.byType(Text)).first);
      await tester.until(find.text('Use this plan'));
      await check();
      await tester.drag(_page, const Offset(0, -500));
      await tester.settle();
      await check();

      await tester.hit(find.byTooltip('Back'));
      await tester.hit(find.byTooltip('Back'));
      await tester.reach(find.text('A single workout'));
      await tester.hit(find.text('A single workout'));
      await tester.until(find.byType(WorkoutRow));
      await check();
      await tester.reach(find.byType(WorkoutRow).first);
      await tester.hit(find.descendant(of: find.byType(WorkoutRow).first, matching: find.byType(Text)).first);
      await tester.until(find.text('Start'));
      await check();
      semantics.dispose();
    });
  }

  testWidgets('every plan of ours has the safety line, and names no doctor itself', (tester) async {
    final source = ShippedPlans();
    for (final oneDay in [false, true]) {
      final found = await tester.ask(() => source.find(planFilter(oneDay: oneDay), limit: 1000));
      for (final card in found.plans) {
        final plan = await tester.ask(card.open);
        expect(plan.about, isNot(contains('doctor')), reason: card.title);
        await tester.pumpWidget(const SizedBox());
        await tester.show(PlanPage(plan));
        await tester.until(find.text(oneDay ? 'Start' : 'Use this plan'));
        await tester.reach(find.text(safetyLine));
      }
    }
  });

  testWidgets('a week that repeats one routine is a week, not a one-day workout', (tester) async {
    final document = File('docs/plan-format.md').readAsStringSync();
    final first = document.split('```json\n')[1].split('```')[0];
    final plan = await tester.ask(() => store.readPlan(json: first));
    expect(plan.routines, hasLength(1));
    expect(isOneDay(plan), isFalse);
    await tester.show(PlanPage(plan));
    await tester.answer();
    expect(find.text('Use this plan'), findsOneWidget);
    expect(find.text('Start'), findsNothing);
  });

  testWidgets('a day is kept by Put on a day, and shows on Today without a week', (tester) async {
    await tester.openApp();
    await tester.toSingle();
    await tester.hit(find.text(held('Gym once a week, 45 min')));
    await tester.until(find.text('Start'));
    await tester.hit(find.text('Put on a day'));
    await tester.hit(find.text('Saturday'));
    await tester.until(find.byType(TodayPage));
    final days = await tester.ask(() => viewWeek(today()));
    final changed = days.where((d) => d.changed).single;
    expect((changed.day, changed.routineId != null), (5, true));
    expect(find.byType(DayBars), findsOneWidget);
  });

  testWidgets('the replace sheet can keep a week for later, and warns of changed dates', (tester) async {
    await tester.openApp();
    await tester.ask(() => store.setDate(date: dateText(today()), routineId: null));
    await tester.toFind();
    await tester.hit(find.byType(PlanRow).first);
    await tester.until(find.text('Use this plan'));
    await tester.hit(find.text('Use this plan'));
    expect(find.textContaining('Changes you made to single days are lost'), findsOneWidget);
    await tester.hit(find.text('Save for later'));
    expect(find.text('Saved for later, in Plans.'), findsOneWidget);
    final weeks = await tester.ask(store.weeks);
    expect((weeks.length, weeks.single.active), (1, false));
    expect((await tester.ask(() => viewWeek(today()))).where((d) => d.changed), hasLength(1));
  });

  testWidgets('a plan says that it needs a gym, unless its title does', (tester) async {
    Future<void> page(String title, String place, {int days = 2}) async {
      final routines = [
        for (var i = 0; i < days; i++)
          '{"name":"Day $i","exercises":[{"id":"barbell-bench-press","sets":[{"reps":[5,5],"rest":60}]}]}',
      ].join(',');
      final file = '{"format":1,"title":"$title","place":"$place","days":$days,"routines":[$routines]}';
      final plan = await tester.ask(() => store.readPlan(json: file));
      await tester.pumpWidget(const SizedBox());
      await tester.show(PlanPage(plan));
      await tester.until(find.text(days == 1 ? 'Start' : 'Use this plan'));
    }

    Finder line(String pattern) => find.textContaining(RegExp(pattern));
    await page('Mine', 'gym');
    expect(line(r'^About \d+ min a day, at the gym$'), findsOneWidget);
    await page('Mine', 'gym', days: 1);
    expect(line(r'^About \d+ min, at the gym$'), findsOneWidget);
    await page('Short, 20 min', 'gym', days: 1);
    expect(find.text('At the gym'), findsOneWidget);
    await page('My gym week', 'gym');
    expect(line(r'^About \d+ min a day$'), findsOneWidget);
    await page('Mine', 'none');
    expect(line(r'^About \d+ min a day, at home$'), findsOneWidget);
  });

  testWidgets('switching the first week names changed days only when the person changed some', (tester) async {
    await tester.openApp();
    // A first week taken on a Thursday: its Friday is dated, by the app and not by anyone.
    final first = (await tester.ask(() => offeredWeek(core.Place.gym, 3, Start.newToIt)));
    final plan = await tester.ask(first.open);
    await tester.ask(
      () => store.usePlanWeek(
        name: plan.title,
        routines: plan.routines,
        days: plan.week,
        week: weekDates(today()),
        todayDate: dateText(today()),
      ),
    );
    await tester.toFind();
    await tester.hit(find.byType(PlanRow).at(1));
    await tester.until(find.text('Use this plan'));
    await tester.hit(find.text('Use this plan'));
    expect(find.text('Change your plan?'), findsOneWidget);
    expect(find.textContaining('Changes you made to single days are lost'), findsNothing);

    await tester.hit(find.text('Not now'));
    await tester.ask(() => store.setDate(date: dateText(today()), routineId: null));
    await tester.hit(find.text('Use this plan'));
    expect(find.textContaining('Changes you made to single days are lost'), findsOneWidget);
  });

  testWidgets('routines no day uses are shown under the week and saved with it', (tester) async {
    const file =
        '{"format":1,"title":"Spare","place":"gym","days":1,"routines":['
        '{"name":"Press day","exercises":[{"id":"barbell-bench-press","sets":[{"reps":[5,5],"rest":60}]}]},'
        '{"name":"Pull day","exercises":[{"id":"lat-pulldown","sets":[{"reps":[5,5],"rest":60}]}]}]}';
    final plan = await tester.ask(() => store.readPlan(json: file));
    await tester.show(PlanPage(plan));
    await tester.until(find.text('Use this plan'));
    await tester.reach(find.text('Pull day'));
    expect(find.text('Also in this plan'), findsOneWidget);
    await tester.hit(find.text('Pull day'));
    await tester.reach(find.text('Lat pulldown'));
    await tester.hit(find.text('Use this plan'));
    expect(await tester.names(), ['Press day', 'Pull day']);
  });

  testWidgets('a week that differs only in what is a warm-up is not the one that is yours', (tester) async {
    String file(String part) =>
        '{"format":1,"title":"Mine already","place":"gym","days":2,"week":[0,null,0,null,null,null,null],'
        '"routines":[{"name":"Press day","exercises":[{"id":"treadmill-run",$part"sets":[{"seconds":300,"rest":0}]},'
        '{"id":"barbell-bench-press","sets":[{"reps":[5,5],"rest":60}]}]}]}';
    final mine = await tester.ask(() => store.readPlan(json: file('')));
    await tester.ask(
      () => store.usePlanWeek(
        name: mine.title,
        routines: mine.routines,
        days: mine.week,
        week: weekDates(DateTime(2026, 12, 28)),
        todayDate: '2026-12-28',
      ),
    );
    final other = await tester.ask(() => store.readPlan(json: file('"part":"warm-up",')));
    await tester.show(PlanPage(other));
    await tester.until(find.text('Use this plan'));
    expect(find.text('This is your plan.'), findsNothing);
  });

  testWidgets('the plan that is already yours says so and has no button', (tester) async {
    const file =
        '{"format":1,"title":"Mine already","place":"gym","days":2,"week":[0,null,0,null,null,null,null],'
        '"routines":[{"name":"Press day","exercises":[{"id":"barbell-bench-press","sets":[{"reps":[5,5],"rest":60}]}]}]}';
    final plan = await tester.ask(() => store.readPlan(json: file));
    await tester.ask(() async {
      await store.usePlanWeek(
        name: plan.title,
        routines: plan.routines,
        days: plan.week,
        week: weekDates(DateTime(2026, 12, 28)),
        todayDate: '2026-12-28',
      );
      // The weights put in since are the person's own and do not make it another week.
      final mine = (await store.routines()).single;
      final entry = mine.exercises.single;
      final heavier = core.PlannedSet(
        setType: entry.sets.single.setType,
        target: const core.Values(weightGrams: 60000, reps: 5),
        restS: entry.sets.single.restS,
      );
      await store.saveRoutine(
        routine: core.Routine(
          id: mine.id,
          name: mine.name,
          exercises: [
            core.RoutineExercise(
              section: Section.workout,
              exerciseId: entry.exerciseId,
              notes: '',
              sets: [heavier],
              alternatives: const [],
            ),
          ],
        ),
      );
      await store.setDate(date: dateText(today()), routineId: null);
    });
    await tester.show(PlanPage(plan));
    await tester.until(find.text('This is your plan.'));
    expect(find.text('Use this plan'), findsNothing);
  });

  testWidgets('your plan stands first, with its days; without one the tab says so', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.openApp();
    await tester.toPlans();
    expect(find.text('No plan yet'), findsOneWidget);
    expect(find.text('Find a plan'), findsOneWidget);
    expect(find.text('Your workouts'), findsNothing);
    expect(find.text('Saved for later'), findsNothing);

    await tester.ask(() async {
      final id = await store.saveRoutine(routine: _routine('Press day'));
      final week = await store.saveWeek(
        week: core.Week(id: 0, name: 'Mine', days: [id, null, id, null, null, null, null], active: false),
        todayDate: '2026-12-28',
      );
      await store.useWeek(id: week, todayDate: '2026-12-28');
      await store.saveWeek(
        week: core.Week(id: 0, name: 'Old one', days: [null, id, null, null, null, null, null], active: false),
        todayDate: '2026-12-28',
      );
    });
    dataChanged.value++;
    await tester.settle();
    expect(find.text('No plan yet'), findsNothing);
    expect(find.text('Mine'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^Monday, Press day, \d+ minutes')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^Wednesday, Press day, \d+ minutes')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^Tuesday, rest')), findsOneWidget);
    await tester.reach(find.text('Find a plan'));
    await tester.reach(find.text('Old one'));
    expect(find.text('Saved for later'), findsOneWidget);
    expect(find.text('Your workouts'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^1 exercise, \d+ min$')), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a day of the week on the tab is moved with taps alone', (tester) async {
    await tester.openApp();
    await tester.toPlans();
    final id = await tester.ask(() async {
      final id = await store.saveRoutine(routine: _routine('Press day'));
      final week = await store.saveWeek(
        week: core.Week(id: 0, name: 'Mine', days: [id, null, null, null, null, null, null], active: false),
        todayDate: '2026-12-28',
      );
      await store.useWeek(id: week, todayDate: '2026-12-28');
      return id;
    });
    dataChanged.value++;
    await tester.settle();
    await tester.hit(find.bySemanticsLabel(RegExp('^Monday, Press day')));
    await tester.until(find.text('Move it to another day'));
    await tester.hit(find.text('Move it to another day'));
    await tester.until(find.text('Friday'));
    await tester.hit(find.text('Friday'));
    final active = (await tester.ask(store.weeks)).firstWhere((w) => w.active);
    expect(active.days, [null, null, null, null, id, null, null]);
  });

  testWidgets('a screen reader hears which workout it moves', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.openApp();
    await tester.toPlans();
    await tester.ask(() async {
      await store.saveRoutine(routine: _routine('First'));
      await store.saveRoutine(routine: _routine('Second'));
    });
    dataChanged.value++;
    await tester.settle();
    for (final (name, move) in [('First', 'Move down'), ('Second', 'Move up')]) {
      await tester.reach(find.text(name));
      final node = tester.getSemantics(find.text(name)).getSemanticsData();
      expect(node.label, contains(name));
      expect(
        [for (final a in node.customSemanticsActionIds ?? <int>[]) CustomSemanticsAction.getAction(a)!.label],
        [move],
        reason: name,
      );
    }
    semantics.dispose();
  });

  testWidgets('your workouts are those of the plan in use and those in no plan', (tester) async {
    await tester.openApp();
    await tester.toPlans();
    final ids = await tester.ask(() async {
      final ids = <String, int>{};
      for (final name in ['Used', 'Both', 'Kept only', 'Loose', 'Last']) {
        ids[name] = await store.saveRoutine(routine: _routine(name));
      }
      final week = await store.saveWeek(
        week: core.Week(
          id: 0,
          name: 'Mine',
          days: [ids['Used'], ids['Both'], null, null, null, null, null],
          active: false,
        ),
        todayDate: '2026-12-28',
      );
      await store.useWeek(id: week, todayDate: '2026-12-28');
      await store.saveWeek(
        week: core.Week(
          id: 0,
          name: 'Later',
          days: [ids['Both'], ids['Kept only'], null, null, null, null, null],
          active: false,
        ),
        todayDate: '2026-12-28',
      );
      return ids;
    });
    dataChanged.value++;
    await tester.settle();
    for (final name in ['Used', 'Both', 'Loose', 'Last']) {
      await tester.reach(find.widgetWithText(ValueRow, name));
      expect(find.widgetWithText(ValueRow, name), findsOneWidget);
    }
    expect(find.text('Kept only'), findsNothing);
    // Moving counts among all, the hidden one too.
    final row = tester.widget<Semantics>(
      find.ancestor(of: find.widgetWithText(ValueRow, 'Last'), matching: find.byType(Semantics)).first,
    );
    final up = row.properties.customSemanticsActions!.entries.firstWhere((e) => e.key.label == 'Move up');
    await tester.runAsync(() async => up.value());
    await tester.settle();
    expect(await tester.names(), ['Used', 'Both', 'Kept only', 'Last', 'Loose']);
    expect(ids, hasLength(5));
  });

  testWidgets('"Make my own" asks: a plan or a workout', (tester) async {
    await tester.openApp();
    await tester.toPlans();
    await tester.reach(find.text('Make my own'));
    await tester.hit(find.text('Make my own'));
    expect(find.text('Put a workout on each day you train'), findsOneWidget);
    await tester.hit(find.text('A workout'));
    await tester.until(find.byType(RoutineEditor));
  });

  testWidgets('the filters begin with the place and days of the plan in use, which says you follow it', (tester) async {
    await tester.openApp();
    final card = await tester.ask(() => offeredWeek(core.Place.none, 3, Start.newToIt));
    final plan = await tester.ask(card.open);
    await tester.ask(
      () => store.usePlanWeek(
        name: plan.title,
        routines: plan.routines,
        days: plan.week,
        week: weekDates(today()),
        todayDate: dateText(today()),
      ),
    );
    await tester.toFind();
    expect(find.text('No equipment'), findsOneWidget);
    expect(find.text('${card.days} days'), findsOneWidget);
    expect(find.text('This is your plan.'), findsOneWidget);
    await tester.hit(find.text(held(card.title)));
    await tester.until(find.text('This is your plan.'));
    expect(find.text('Use this plan'), findsNothing);
  });

  testWidgets('no plan like that: everything can be shown again', (tester) async {
    await tester.openApp();
    await tester.toFind();
    await tester.hit(find.text('Any place'));
    await tester.hit(find.text('Dumbbells'));
    await tester.hit(find.text('Any days'));
    await tester.hit(find.text('6 days'));
    await tester.until(find.text('No plan like that yet.'));
    await tester.hit(find.text('Show all again'));
    await tester.until(find.byType(PlanRow));
    expect((find.text('Any place').evaluate().length, find.text('Any days').evaluate().length), (1, 1));
  });
}
