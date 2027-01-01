/// What the app asks by itself in a person's first two weeks: three things, never two on one
/// page. A fourth needs a place here first, and `test/done_questions_test.dart` holds the order.
library;

import 'package:fit_app/src/rust/api/store.dart' as store;

/// In the order they are asked: at the first rest (`askAboutAlerts`), and on the Done pages of the
/// second and the third workout.
enum Ask { restAlert, backup, trainingDays }

/// What the Done page of the [counted]th workout asks. Workouts of a warm-up alone are not counted.
Ask? askOnDone(int counted) => switch (counted) {
  2 => Ask.backup,
  3 => Ask.trainingDays,
  _ => null,
};

/// What the Done page of this workout asks: only that of the latest one asks anything.
Future<Ask?> askAfter(int workoutId) async {
  final counted = [
    for (final w in await store.workouts(limit: 100))
      if (w.counts) w.id,
  ];
  return counted.firstOrNull == workoutId ? askOnDone(counted.length) : null;
}
