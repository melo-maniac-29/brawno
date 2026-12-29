import 'dart:convert';
import 'dart:io';

import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/published.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support.dart';
import 'fake.dart';
import 'plans.dart';

class _Shipped implements Plans {
  @override
  Future<PlanResults> find(PlanFilter filter, {String? after, int limit = 20}) async =>
      (plans: <PlanCard>[], next: null);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useRealStore();

  test('a card says days, length and muscles from what the list sends', () async {
    final service = FakeService()
      ..answers['GET /v1/plans'] = {
        'items': [
          summary(week: [0, null, null, 0, null, null, null], days: 2),
        ],
        'next': null,
      };
    final source = WithPublished(fakeOnline(service), _Shipped());
    final first = await source.find(planFilter());
    expect(first.next, 'p:');
    final card = (await source.find(planFilter(), after: first.next)).plans.single;
    expect((card.title, card.author, card.days, card.oneDay), ('Ten minutes of legs', 'Asha', 2, false));
    expect(card.week, [true, false, false, true, false, false, false]);
    expect(card.muscles, 'Quads');
    expect(card.groups, {'Legs'});
    // Set-up 30 s, 3 × 30 s of work and 3 × 90 s of rest.
    expect(card.minutes, 5);
    expect(card.picture, isNotNull);
    expect(service.asked.single.query, <String, String>{});
  });

  test('a filter the service does not know is applied here, and only so many empty pages are read', () async {
    final service = FakeService();
    var page = 0;
    service.answers['GET /v1/plans'] = (Asked _) => {
      'items': [summary()],
      'next': 'c${++page}',
    };
    final source = WithPublished(fakeOnline(service), _Shipped());
    final found = await source.find(
      planFilter(oneDay: true, muscle: 'Chest', place: Place.none),
      after: 'p:',
    );
    expect(found.plans, isEmpty);
    expect(found.next, isNull);
    expect(service.asked, hasLength(5));
    expect(service.asked.last.query, {'place': 'none', 'days': '1', 'cursor': 'c4'});
  });

  test('offline is a problem only after the shipped plans', () async {
    final source = WithPublished(fakeOnline(FakeService()..offline = true), _Shipped());
    expect((await source.find(planFilter())).next, 'p:');
    await expectLater(source.find(planFilter(), after: 'p:'), throwsA(isA<Problem>()));
  });

  test('a shipped plan takes as long on a card from the service as it does on the phone', () async {
    // What the service makes of the same files: see service/src/card.rs.
    final cards = jsonDecode(File('test/online/shipped_cards.json').readAsStringSync()) as Map<String, dynamic>;
    final shipped = await (ShippedPlans().find(planFilter(), limit: 100));
    final days = await (ShippedPlans().find(planFilter(oneDay: true), limit: 100));
    final all = [...shipped.plans, ...days.plans];
    expect(all.map((p) => p.id.split('/').last).toSet(), cards.keys.toSet());
    final made = await Cards(fakeOnline(FakeService())).of([
      for (final p in all)
        Published.fromJson(summary(days: p.days)..['card'] = cards[p.id.split('/').last]),
    ]);
    expect(
      {for (final (i, p) in all.indexed) p.id: made[i].minutes},
      {for (final p in all) p.id: p.minutes},
    );
  });

}
