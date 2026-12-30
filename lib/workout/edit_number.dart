import 'package:fit_app/library/how.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/workout/amount.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/number_pad.dart';
import 'package:fit_app/workout/set_name.dart';
import 'package:material_ui/material_ui.dart';

/// Lets the person type one number of the set at [index].
Future<void> editNumber(BuildContext context, WorkoutExercise row, int index, Field field) async {
  final id = row.sets[index].id;
  final amount = Amount(row.exercise, field);
  final set = live.setById(id);
  if (set == null) return;
  final name = setName(row.sets, index);
  final title = name.isEmpty ? listName(row.exercise) : '${listName(row.exercise)}, ${name.toLowerCase()}';
  final number = await openSheet<int>(context, (_) => NumberPad(amount, amount.of(set.values), title: title));
  if (number != null) await live.setValues(id, (v) => amount.put(v, number));
}
