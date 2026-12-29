/// Whose training the history pages show. One's own, unless a subclass says otherwise.
library;

import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;

class Source {
  const Source();

  /// Only one's own training can be changed, and only it leads to the library.
  bool get own => true;

  Future<Exercise> exercise(String id) => store.exercise(id: id);

  Future<List<ProgressPoint>> progress(String id) => store.exerciseProgress(id: id, fromMs: 0);

  Future<List<ExerciseRecord>> records(String id) => store.exerciseRecords(id: id);

  Future<List<ExerciseSession>> history(String id, {int? beforeMs, int? beforeId, required int limit}) =>
      store.exerciseHistory(exerciseId: id, beforeMs: beforeMs, beforeId: beforeId, limit: limit);

  Future<List<WorkoutSummary>> workouts({int? beforeMs, int? beforeId, required int limit}) =>
      store.workouts(beforeMs: beforeMs, beforeId: beforeId, limit: limit);

  Future<Workout> workout(int id) => store.workout(id: id);
}
