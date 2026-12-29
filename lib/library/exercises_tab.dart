import 'package:fit_app/library/exercise_browser.dart';
import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/library/new_exercise.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/rows.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// Every exercise, to look through or add to.
class ExercisesTab extends StatelessWidget {
  const ExercisesTab({super.key});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Scaffold removes the keyboard inset from its body's MediaQuery.
        if (!isBigText(context) || size.maxHeight >= 600 || View.of(context).viewInsets.bottom == 0)
          TabTop(
            'Exercises',
            action: SideButton(
              'New',
              () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const NewExercisePage())),
              semanticLabel: 'New exercise',
              leading: Icons.add,
            ),
          ),
        Expanded(child: ExerciseBrowser(onTap: (e) => openExercise(context, e.id))),
      ],
    ),
  );
}
