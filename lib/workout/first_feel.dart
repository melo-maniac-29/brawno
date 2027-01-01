/// After the first set of an exercise never done before: how was it? The sets to come follow.
library;

import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:material_ui/material_ui.dart';

class FirstFeel extends StatefulWidget {
  /// The exercise whose first set was just done.
  FirstFeel(this.row) : super(key: ValueKey(row.id));
  final WorkoutExercise row;

  @override
  State<FirstFeel> createState() => _FirstFeelState();
}

class _FirstFeelState extends State<FirstFeel> {
  /// Screen state only: the core works every answer out from the set that was done.
  Feel? _said;

  void _say(Feel feel) {
    setState(() => _said = feel);
    live.firstFeel(widget.row.id, feel);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('How was the weight?', style: AppType.small.copyWith(color: context.colors.dim)),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          children: [
            for (final (words, feel) in const [
              ('Too light', Feel.tooLight),
              ('About right', Feel.aboutRight),
              ('Too heavy', Feel.tooHeavy),
            ])
              PillButton(words, () => _say(feel), chosen: _said == feel, small: true),
          ],
        ),
      ],
    ),
  );
}
