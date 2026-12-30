/// Published plans, in the same lists as the shipped ones and after them.
library;

import 'package:fit_app/library/wording.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:fit_app/library/exercise_browser.dart';

/// How many pages of nothing that fits are read before the list is taken to be over.
const _emptyPages = 5;

typedef _Known = ({Map<String, Exercise> exercises, Map<String, String> groups});

/// Turns what the service lists into cards, with what this phone knows of the exercises.
class Cards {
  Cards(this.online);
  final Online online;
  Future<_Known>? _known;

  static Future<_Known> _read() async {
    final exercises = {for (final e in await store.exercises(search: '')) e.id: e};
    final groups = <String, String>{};
    for (final group in muscleGroups) {
      for (final e in await store.exercises(search: '', group: group)) {
        groups[e.id] = group;
        // For the authors' own exercises, which only name a muscle.
        groups.putIfAbsent(muscleName(mainMuscle(e)), () => group);
      }
    }
    return (exercises: exercises, groups: groups);
  }

  /// [routine] without its warm-up and stretch, or all of it where nothing else is left.
  static List<T> _trained<T>(List<T> routine, (int, int)? around) {
    final (before, after) = around ?? (0, 0);
    return before + after < routine.length ? routine.sublist(before, routine.length - after) : routine;
  }

  Future<List<PlanCard>> of(List<Published> plans) async {
    final known = await (_known ??= _read());
    return [for (final plan in plans) _card(plan, known)];
  }

  PlanCard _card(Published plan, _Known known) {
    final (:exercises, :groups) = known;
    final first = plan.week.whereType<int>().where((i) => i < plan.routines.length).firstOrNull ?? 0;
    // What is trained says what a day is about; all of it takes time.
    final trained = [
      for (final (i, routine) in plan.routines.indexed) _trained(routine, plan.around.elementAtOrNull(i)),
    ];
    final opening = trained.elementAtOrNull(first) ?? const [];
    final counts = <String, int>{};
    var total = 0;
    for (final routine in trained) {
      for (final e in routine) {
        total++;
        final group = groups[e.id] ?? groups[muscleName(plan.own[e.id] ?? '')];
        if (group != null) counts[group] = (counts[group] ?? 0) + 1;
      }
    }
    final minutes = [
      for (final routine in plan.routines)
        sessionMinutes([for (final e in routine) (id: e.id, exercise: exercises[e.id], work: e.work, rest: e.rest)]),
    ];
    final muscles = {
      for (final e in opening)
        if (exercises[e.id] case final exercise?) mainMuscle(exercise) else plan.own[e.id] ?? '',
    }.where((m) => m.isNotEmpty).map(muscleName).take(3).join(', ');
    final picture = exercises[opening.firstOrNull?.id];
    return PlanCard(
      id: 'online:${plan.id}',
      title: plan.title,
      author: plan.author.name,
      place: plan.place,
      week: [for (var day = 0; day < 7; day++) plan.week.elementAtOrNull(day) != null],
      days: plan.days,
      oneDay: plan.routines.length == 1 && plan.week.nonNulls.length <= 1,
      minutes: minutes.isEmpty ? 0 : (minutes.reduce((a, b) => a + b) / minutes.length / 5).round() * 5,
      muscles: muscles,
      groups: {
        for (final MapEntry(:key, :value) in counts.entries)
          if (value * 4 >= total) key,
      },
      picture: picture == null ? null : pictureId(picture),
      published: plan,
      open: () async => store.readPlan(json: (await online.ask((api) => api.plan(plan.id))).file),
    );
  }
}

/// The shipped plans, then the published ones. A [Problem] from a page after the shipped ones means
/// only that the published ones are missing.
class WithPublished implements Plans {
  WithPublished(this.online, this.shipped);
  final Online online;
  final Plans shipped;
  late final _cards = Cards(online);

  /// Cursors: `s:` and the shipped list's own, then `p:` and the service's.
  @override
  Future<PlanResults> find(PlanFilter filter, {String? after, int limit = 20}) async {
    if (after == null || after.startsWith('s:')) {
      final page = await shipped.find(filter, after: after?.substring(2), limit: limit);
      return (plans: page.plans, next: page.next == null ? 'p:' : 's:${page.next}');
    }
    var cursor = after.length == 2 ? null : after.substring(2);
    for (var read = 1; ; read++) {
      final page = await online.ask(
        (api) => api.plans(
          place: filter.place,
          // A one-day workout is a plan of one day, so only those need to be asked for.
          days: filter.oneDay ? 1 : filter.days,
          search: filter.search,
          cursor: cursor,
        ),
      );
      final found = [
        for (final card in await _cards.of(page.items))
          if (card.oneDay == filter.oneDay &&
              (filter.days == null || card.days == filter.days) &&
              (filter.muscle == null || card.groups.contains(filter.muscle)) &&
              (filter.minutes == null || card.minutes <= filter.minutes!))
            card,
      ];
      cursor = page.next;
      if (found.isNotEmpty || cursor == null) return (plans: found, next: cursor == null ? null : 'p:$cursor');
      if (read == _emptyPages) return (plans: found, next: null);
    }
  }
}
