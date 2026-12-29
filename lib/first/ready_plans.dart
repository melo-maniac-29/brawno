/// The plans that come with the app, and what was chosen among them.
library;

import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:flutter/services.dart';

/// One routine of a ready plan, as it will be saved.
class Draft {
  Draft(this.routine);
  Routine routine;

  /// Not to be saved.
  var leftOut = false;
}

/// What was chosen, kept while going back and forth between the steps.
class SetupChoices {
  Place place = Place.gym;
  var days = 3;

  /// The routines of each plan looked at, with the changes made to them.
  final _plans = <(Place, int), List<Draft>>{};

  /// The plan for the chosen place and days. Any file in `assets/plans/` that says so is one.
  Future<List<Draft>> plan() async {
    final wanted = (place, days);
    if (_plans[wanted] case final kept?) return kept;
    final files = (await AssetManifest.loadFromAssetBundle(
      rootBundle,
    )).listAssets().where((f) => f.startsWith('assets/plans/') && f.endsWith('.json')).toList()..sort();
    for (final file in files) {
      final plan = await store.readPlan(json: await rootBundle.loadString(file));
      if ((plan.place, plan.days) == wanted) return _plans[wanted] = [for (final r in plan.routines) Draft(r)];
    }
    throw StateError('There is no ready plan for that yet.');
  }
}
