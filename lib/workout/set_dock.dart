import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/workout/amount.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/number_pad.dart';
import 'package:material_ui/material_ui.dart';

Future<bool> completeSet(BuildContext context, WorkoutExercise row, int index) async {
  final set = row.sets[index];
  // A step just pressed may not have reached this page yet. Zero is a valid weight.
  if (row.section == Section.workout &&
      needsWeight(row.exercise) &&
      set.values.weightGrams == null &&
      (await live.settledSet(set.id))?.values.weightGrams == null) {
    if (context.mounted) await editNumber(context, row, index, Field.weight);
    return false;
  }
  return live.complete(set.id);
}

Future<void> editNumber(BuildContext context, WorkoutExercise row, int index, Field field) async {
  final fields = fieldsFor(row.exercise);
  var column = fields.indexOf(field);
  while (index < row.sets.length) {
    final id = row.sets[index].id;
    final amount = Amount(row.exercise, fields[column]);
    final set = live.setById(id);
    if (set == null || !context.mounted) return;
    final result = await showModalBottomSheet<(int?, bool)>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => NumberPad(amount, amount.of(set.values), index + 1),
    );
    if (result == null) return;
    final (number, next) = result;
    if (number != null && !await live.setValues(id, (v) => amount.put(v, number))) return;
    if (!next) return;
    if (++column == fields.length) {
      column = 0;
      index++;
    }
  }
}
