import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:flutter_test/flutter_test.dart';

import 'library_support.dart' hide planned;
import 'live_support.dart' show planned;
import 'week_support.dart';

/// The row of day bars that says [words] to a screen reader.
Finder dayBars(String words) => find.bySemanticsLabel(words);

extension TodayTester on WidgetTester {
  /// A workout of [routine] ten days before the week began, so this is not the first ever.
  Future<void> trained(int routine) => done(routine, -7);

  /// A warm-up, two exercises and a stretch.
  Future<int> wholeHour() => core(() {
    RoutineExercise part(Section section, String id, PlannedSet set) =>
        RoutineExercise(section: section, exerciseId: id, notes: '', sets: [set], alternatives: const []);
    return store.saveRoutine(
      routine: Routine(
        id: 0,
        name: 'Whole',
        exercises: [
          part(Section.warmUp, 'barbell-squat', planned(grams: 20000, reps: 10)),
          part(Section.workout, bench, planned(grams: 22500, reps: 8)),
          part(Section.workout, row, planned(grams: 40000, reps: 8)),
          part(Section.stretch, 'suspension-chest-stretch', planned(seconds: 30)),
        ],
      ),
    );
  });
}
