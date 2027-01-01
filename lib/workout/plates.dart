/// What goes on each side of the bar for the weight of a set.
library;

import 'package:fit_app/app.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:material_ui/material_ui.dart';

/// "Each side: 20 + 2.5 kg". Null for anything but a barbell, and where the plates do not make it.
String? platesText(Exercise exercise, int? grams, Settings settings) {
  if (grams == null || !exercise.equipment.contains('Barbell')) return null;
  final side = store.plates(totalGrams: grams, settings: settings);
  if (side == null) return null;
  if (side.isEmpty) return 'The bar alone';
  final each = [for (final plate in side) formatWeight(plate.toInt(), pounds: settings.pounds)];
  return 'Each side: ${each.join(' + ')} ${settings.pounds ? 'lb' : 'kg'}';
}

/// The bars a gym has, in grams, for Settings.
Map<int, String> barChoices(bool pounds) => {
  for (final bar in pounds ? const [45, 35, 15] : const [20, 15, 10])
    (pounds ? (bar * gramsPerPound).round() : bar * 1000): '$bar ${pounds ? 'lb' : 'kg'}',
};

class PlatesLine extends StatelessWidget {
  const PlatesLine(this.exercise, this.grams, {super.key});
  final Exercise exercise;
  final int? grams;

  @override
  Widget build(BuildContext context) {
    final text = platesText(exercise, grams, settings.value);
    return text == null ? const SizedBox.shrink() : Text(text, style: AppType.say.copyWith(color: context.colors.dim));
  }
}
