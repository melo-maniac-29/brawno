/// Where the plans to choose from come from.
library;

import 'package:fit_app/library/wording.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:flutter/services.dart';

/// Which plans are wanted. Null means any.
typedef PlanFilter = ({Place? place, int? days});

/// What a list shows of a plan. The plan itself comes with [open].
class PlanCard {
  const PlanCard({
    required this.id,
    required this.title,
    required this.place,
    required this.days,
    required this.minutes,
    required this.moving,
    required this.open,
  });

  /// The same for the same plan every time it is found.
  final String id;
  final String title;
  final Place place;
  final int days, minutes;

  /// A few of its exercises, as the ids of their pictures.
  final List<String> moving;
  final Future<Plan> Function() open;
}

/// One page of results. [next] asks for the page after it, and is null on the last one.
typedef PlanResults = ({List<PlanCard> plans, String? next});

/// A list of plans. The one in the app reads its files; an online one can take its place.
abstract interface class Plans {
  /// The first page, or the one after [after]: the [PlanResults.next] of the page before, with the
  /// same filter. Only the source knows what it says.
  Future<PlanResults> find(PlanFilter filter, {String? after, int limit = 20});
}

/// The plans in use everywhere.
Plans plans = ShippedPlans();

/// Every file in `assets/plans/`. They are read once, the first time they are asked for.
class ShippedPlans implements Plans {
  List<PlanCard>? _all;

  @override
  Future<PlanResults> find(PlanFilter filter, {String? after, int limit = 20}) async {
    final all = _all ??= await _read();
    final found = [
      for (final p in all)
        if ((filter.place == null || p.place == filter.place) && (filter.days == null || p.days == filter.days)) p,
    ];
    // Here the cursor is the last plan of the page before.
    final from = after == null ? 0 : found.indexWhere((p) => p.id == after) + 1;
    final page = found.skip(from).take(limit).toList();
    return (plans: page, next: found.length > from + limit ? page.last.id : null);
  }

  Future<List<PlanCard>> _read() async {
    final files = (await AssetManifest.loadFromAssetBundle(
      rootBundle,
    )).listAssets().where((f) => f.startsWith('assets/plans/') && f.endsWith('.json')).toList()..sort();
    final read = [
      for (final file in files) (file, await store.readPlan(json: await rootBundle.loadString(file, cache: false))),
    ];
    final exercises = await exercisesById([
      for (final (_, plan) in read)
        for (final r in plan.routines)
          for (final e in r.exercises) e.exerciseId,
    ]);
    final cards = [
      for (final (file, plan) in read)
        PlanCard(
          id: file,
          title: plan.title,
          place: plan.place,
          days: plan.days,
          minutes: planMinutes(plan.routines),
          moving: [for (final id in movingExercises(plan.routines)) pictureId(exercises[id]!)],
          open: () async => plan,
        ),
    ];
    // Gym first, then by days; the files' names give the order among the rest.
    return cards..sort((a, b) {
      final place = a.place.index - b.place.index;
      final days = place != 0 ? place : a.days - b.days;
      return days != 0 ? days : a.id.compareTo(b.id);
    });
  }
}

/// The length of one session, on average. To 5 minutes.
int planMinutes(List<Routine> routines) => routines.isEmpty
    ? 0
    : (routines.fold(0, (total, r) => total + routineMinutes(r)) / routines.length / 5).round() * 5;

/// Up to [count] different exercises, one from each routine in turn.
List<String> movingExercises(List<Routine> routines, {int count = 4}) {
  final found = <String>{};
  for (var i = 0; found.length < count && routines.any((r) => i < r.exercises.length); i++) {
    for (final r in routines) {
      if (i < r.exercises.length && found.length < count) found.add(r.exercises[i].exerciseId);
    }
  }
  return found.toList();
}

/// The plans for [place] and [days] a week. When there are none, those for the nearest number of
/// days, fewer before more. The answer says which number that is.
Future<({List<PlanCard> plans, int days})> plansFor(Plans source, Place place, int days) async {
  for (var away = 0; away < 7; away++) {
    for (final near in {days - away, days + away}) {
      if (near < 1 || near > 7) continue;
      final found = (await source.find((place: place, days: near))).plans;
      if (found.isNotEmpty) return (plans: found, days: near);
    }
  }
  return (plans: <PlanCard>[], days: days);
}
