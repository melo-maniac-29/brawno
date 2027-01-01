/// Where the plans to choose from come from.
library;

import 'package:fit_app/library/exercise_browser.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/online/api.dart' show Published;
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:flutter/services.dart';

/// Which plans are wanted: whole weeks or, with [oneDay], single workouts. Null means any.
/// [muscle] is one of [muscleGroups], and [minutes] the longest it may take.
/// [search] is words of the title.
typedef PlanFilter = ({bool oneDay, Place? place, int? days, String? muscle, int? minutes, String? search});

/// Whole weeks, or one-day workouts, for [place].
PlanFilter planFilter({bool oneDay = false, Place? place, int? days, String? muscle, int? minutes, String? search}) =>
    (oneDay: oneDay, place: place, days: days, muscle: muscle, minutes: minutes, search: search);

/// The number of days in [there] nearest to [wanted], fewer before more. Null when there are none.
int? nearestDays(Iterable<int> there, int wanted) {
  for (var away = 0; away < 7; away++) {
    for (final near in [wanted - away, wanted + away]) {
      if (there.contains(near)) return near;
    }
  }
  return null;
}

/// A plan of one routine on at most one day is a one-day workout; all others are a whole week.
bool isOneDay(Plan plan) => plan.routines.length == 1 && plan.week.nonNulls.length <= 1;

/// What a list shows of a plan. The plan itself comes with [open].
class PlanCard {
  const PlanCard({
    required this.id,
    required this.title,
    required this.author,
    required this.place,
    required this.week,
    required this.days,
    required this.oneDay,
    required this.minutes,
    required this.muscles,
    required this.groups,
    required this.open,
    this.published,
    this.about = '',
  });

  /// What the plan says of itself. Empty for a published one, whose list does not carry it.
  final String about;

  /// What the service says of a published plan; null for one that ships with the app.
  final Published? published;

  /// The same for the same plan every time it is found.
  final String id;
  final String title, author;
  final Place place;

  /// Monday first, whether that day has a workout.
  final List<bool> week;
  final int days, minutes;
  final bool oneDay;

  /// "Chest, Shoulders, Side Delts", of its first workout.
  final String muscles;

  /// The groups it mainly trains.
  final Set<String> groups;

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

/// The plans that come with the app.
final shippedPlans = ShippedPlans();

/// The plans in use everywhere.
Plans plans = shippedPlans;

/// How one stands to lifting, or without equipment to training. [gently] is for someone older,
/// unsteady, or back after a long time.
enum Start { newToIt, lifts, gently }

/// The plan for those who go gently. It needs a chair and a wall, at the gym as at home.
const gentleFile = 'assets/plans/none-3-02-steady-start.json';

/// With dumbbells, someone new gets the full body days only, not the split made for more.
const _mostNewWithDumbbells = 3;

/// The one week of ours offered to these answers. A week whose file name ends in "-start" is for
/// someone new; at the gym they get no other, and those who lift none of them. Then comes the
/// number of days nearest to [days], fewer before more, and the first by file name.
Future<PlanCard> offeredWeek(Place place, int days, Start start) async {
  final weeks = (await shippedPlans.find(planFilter(), limit: 1000)).plans;
  if (start == Start.gently) return weeks.singleWhere((p) => p.id == gentleFile);
  final fit = weeks.where(
    (p) =>
        p.place == place &&
        (place != Place.gym || p.id.endsWith('-start.json') == (start == Start.newToIt)) &&
        (place != Place.dumbbells || start != Start.newToIt || p.days <= _mostNewWithDumbbells),
  );
  final nearest = nearestDays(fit.map((p) => p.days), days);
  return fit.firstWhere((p) => p.days == nearest);
}

/// The same kind of week as [shown] with the next lower minutes, if there is one.
Future<PlanCard?> shorterWeek(Place place, PlanCard shown, Start start) async {
  if (start == Start.gently) return null;
  final weeks = (await shippedPlans.find(planFilter(), limit: 1000)).plans;
  final shorter = [
    for (final p in weeks)
      if (p.place == place &&
          p.days == shown.days &&
          p.minutes < shown.minutes &&
          p.id != gentleFile &&
          (place != Place.gym || p.id.endsWith('-start.json') == (start == Start.newToIt)))
        p,
  ]..sort((a, b) => b.minutes - a.minutes);
  return shorter.firstOrNull;
}

/// Whether [words] tell already that it is done at [place].
bool saysPlace(String words, Place place) =>
    RegExp(place == Place.gym ? 'gym' : 'home|dumbbell|equipment', caseSensitive: false).hasMatch(words);

/// The sentence with which a plan says it is for people who lift already. Null when it says none.
String? forLifters(Plan plan) => RegExp(r'For people who\b[^.!?]*\blift[^.!?]*[.!?]').stringMatch(plan.about);

/// The weeks of ours to choose from instead of [shown]: the others of its place and number of days,
/// and the gentle one. To someone new or gentle, those made for people who lift come last.
Future<List<PlanCard>> otherWeeks(Place place, PlanCard shown, Start start) async {
  final weeks = (await shippedPlans.find(planFilter(), limit: 1000)).plans;
  final others = [
    for (final p in weeks)
      if (p.id != shown.id && p.id != gentleFile && p.place == place && p.days == shown.days) p,
    if (shown.id != gentleFile) weeks.singleWhere((p) => p.id == gentleFile),
  ];
  if (start == Start.lifts) return others;
  final forThem = <String>{
    for (final p in others)
      if (forLifters(await p.open()) != null) p.id,
  };
  return [...others.where((p) => !forThem.contains(p.id)), ...others.where((p) => forThem.contains(p.id))];
}

/// Every file in `assets/plans/`. They are read once, the first time they are asked for.
class ShippedPlans implements Plans {
  List<PlanCard>? _all;

  @override
  Future<PlanResults> find(PlanFilter filter, {String? after, int limit = 20}) async {
    final all = _all ??= await _read();
    final found = [
      for (final p in all)
        if (p.oneDay == filter.oneDay &&
            (filter.place == null || p.place == filter.place) &&
            (filter.days == null || p.days == filter.days) &&
            (filter.muscle == null || p.groups.contains(filter.muscle)) &&
            (filter.minutes == null || p.minutes <= filter.minutes!) &&
            (filter.search == null || p.title.toLowerCase().contains(filter.search!.toLowerCase())))
          p,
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
    final groupOf = <String, String>{
      for (final group in muscleGroups)
        for (final e in await store.exercises(search: '', group: group)) e.id: group,
    };
    final cards = [for (final (file, plan) in read) _card(file, plan, exercises, groupOf)];
    // Gym first, then by days; the files' names give the order among the rest.
    return cards..sort((a, b) {
      final place = a.place.index - b.place.index;
      final days = place != 0 ? place : a.days - b.days;
      return days != 0 ? days : a.id.compareTo(b.id);
    });
  }

  PlanCard _card(String file, Plan plan, Map<String, Exercise> exercises, Map<String, String> groupOf) {
    final first = plan.week.whereType<int>().firstOrNull ?? 0;
    final counts = <String, int>{};
    var total = 0;
    for (final r in plan.routines) {
      // Loosening up and stretching are not what a plan is picked for.
      for (final e in mainPart(r)) {
        total++;
        if (groupOf[e.exerciseId] case final group?) counts[group] = (counts[group] ?? 0) + 1;
      }
    }
    return PlanCard(
      id: file,
      title: plan.title,
      author: plan.author,
      place: plan.place,
      week: [for (final slot in plan.week) slot != null],
      days: plan.days,
      oneDay: isOneDay(plan),
      minutes: planMinutes(plan.routines, exercises),
      muscles: routineMuscles(plan.routines[first], exercises),
      // A quarter of the exercises or more.
      groups: {
        for (final MapEntry(:key, :value) in counts.entries)
          if (value * 4 >= total) key,
      },
      about: plan.about,
      open: () async => plan,
    );
  }
}

/// The length of one session, on average. To 5 minutes.
int planMinutes(List<Routine> routines, Map<String, Exercise> exercises) => routines.isEmpty
    ? 0
    : (routines.fold(0, (total, r) => total + routineMinutes(r, exercises)) / routines.length / 5).round() * 5;
