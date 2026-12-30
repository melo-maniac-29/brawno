import 'package:fit_app/src/rust/third_party/fit_core/model.dart';

/// Which set of its exercise the one at [at] is, in words: "Set 2 of 3". Warm-up sets are not
/// counted, and the only set of an exercise has no number. Empty then.
String setName(List<WorkoutSet> sets, int at) {
  final set = sets[at];
  if (set.setType == SetType.warmUp) return 'Warm-up set';
  final counted = sets.where((s) => s.setType != SetType.warmUp).length;
  if (counted < 2) return '';
  final number = sets.take(at + 1).where((s) => s.setType != SetType.warmUp).length;
  return 'Set $number of $counted';
}
