/// How to do an exercise: a sentence or two, the 3D and its common mistakes.
library;

import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/library/form_choices.dart';
import 'package:fit_app/library/how.dart';
import 'package:fit_app/library/model_view.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/sheet.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

Future<void> showHowTo(BuildContext context, Exercise exercise) async {
  final page = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => Settle(
      child: SafeArea(
        child: SizedBox(height: MediaQuery.sizeOf(context).height * 0.9, child: _HowTo(exercise)),
      ),
    ),
  );
  if (page == true && context.mounted) await openExercise(context, exercise.id);
}

class _HowTo extends StatefulWidget {
  const _HowTo(this.exercise);
  final Exercise exercise;

  @override
  State<_HowTo> createState() => _HowToState();
}

class _HowToState extends State<_HowTo> {
  String? _mistake;
  var _turnable = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final exercise = widget.exercise;
    final clip = exercise.clipId;
    final how = howText(exercise);
    // Room for the download or what went wrong, also in large words.
    final height = MediaQuery.textScalerOf(context).scale(300).clamp(300.0, 380.0);
    return SheetPage(exercise.name, [
      if (how != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Text(how, style: AppType.text),
        ),
      if (hasClip(clip)) ...[
        SizedBox(
          height: height,
          child: Semantics(
            container: true,
            label: '${exercise.name} in 3D.${_turnable ? ' Drag to turn.' : ''}',
            // The native view is costly, so there is one only while it can be seen.
            child: OnScreen(
              initially: false,
              builder: (context, onScreen) => onScreen
                  ? ModelView(
                      clip!,
                      mistake: _mistake,
                      background: c.up,
                      onTurnable: (can) => setState(() => _turnable = can),
                    )
                  : const SizedBox.expand(),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 8),
          child: ExcludeSemantics(
            // Its room is kept, so nothing jumps when the figure is there.
            child: Visibility(
              visible: _turnable,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: Text(
                'Drag to turn',
                textAlign: TextAlign.center,
                style: AppType.small.copyWith(color: c.dim),
              ),
            ),
          ),
        ),
        FormChoices(exercise, chosen: _mistake, onChoose: (mistake) => setState(() => _mistake = mistake)),
      ] else
        SizedBox(height: height, child: ExerciseImage(pictureId(exercise))),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Align(
          alignment: Alignment.centerLeft,
          child: QuietAction('More about it', () => Navigator.pop(context, true)),
        ),
      ),
    ]);
  }
}
