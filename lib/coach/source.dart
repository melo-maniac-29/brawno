/// A client's training, for the history pages to show as they show one's own.
library;

import 'package:fit_app/progress/source.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;

class ClientSource extends Source {
  const ClientSource(this.account, this.relation);
  final String account, relation;

  @override
  bool get own => false;

  @override
  Future<Exercise> exercise(String id) => store.viewExercise(account: account, relation: relation, id: id);

  @override
  Future<List<ProgressPoint>> progress(String id) =>
      store.viewExerciseProgress(account: account, relation: relation, id: id, fromMs: 0);

  @override
  Future<List<ExerciseRecord>> records(String id) =>
      store.viewExerciseRecords(account: account, relation: relation, id: id);

  @override
  Future<List<ExerciseSession>> history(String id, {int? beforeMs, int? beforeId, required int limit}) =>
      store.viewExerciseHistory(
        account: account,
        relation: relation,
        exerciseId: id,
        beforeMs: beforeMs,
        beforeId: beforeId,
        limit: limit,
      );

  @override
  Future<List<WorkoutSummary>> workouts({int? beforeMs, int? beforeId, required int limit}) =>
      store.viewWorkouts(account: account, relation: relation, beforeMs: beforeMs, beforeId: beforeId, limit: limit);

  @override
  Future<Workout> workout(int id) => store.viewWorkout(account: account, relation: relation, id: id);
}
