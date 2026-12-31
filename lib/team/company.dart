/// Who a shared picture may say it was with. A name is only there for a friend who allows it on
/// pictures, which is asked of the service at that moment: not known means no name. It is the name
/// they have now, not the one kept with the workout.
library;

import 'package:fit_app/online/online.dart';
import 'package:fit_app/share/card.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' show WorkoutPerson;

/// The name of each account that allows it, as far as the service can be asked now.
Future<Map<String, String>> _allowing() async {
  final part = online;
  final by = part?.current;
  if (part == null || by == null) return const {};
  try {
    final allowing = <String, String>{};
    String? cursor;
    do {
      final page = await part.act(by, 'GET', '/v1/me/friends', query: {'cursor': cursor});
      for (final friend in page['items'] as List) {
        if (friend case {'id': final String id, 'name': final String name, 'may_name': true}) allowing[id] = name;
      }
      cursor = page['next'] as String?;
    } while (cursor != null);
    return allowing;
  } on Object {
    return const {};
  }
}

Future<List<String>> _named(List<WorkoutPerson> people) async {
  final allowing = await _allowing();
  return [for (final person in people) ?allowing[person.account]];
}

/// Those [workout] was trained with, or null where it was done alone.
Future<Company?> companyOf(int workout) async {
  final people = await store.workoutPeople(id: workout);
  return people.isEmpty ? null : (count: people.length, most: false, names: _named(people));
}

/// The one trained with most often from [from] up to [to], or null where nobody was.
Future<Company?> mostOftenWith(DateTime from, DateTime to) async {
  final people = await store.peopleBetween(fromMs: from.millisecondsSinceEpoch, toMs: to.millisecondsSinceEpoch);
  return people.isEmpty ? null : (count: 1, most: true, names: _named([people.first]));
}
