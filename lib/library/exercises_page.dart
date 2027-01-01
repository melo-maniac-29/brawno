import 'package:fit_app/library/exercise_browser.dart';
import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/library/new_exercise.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:material_ui/material_ui.dart';

/// Every exercise, to look through or add to. Opens from Plans.
class ExercisesPage extends StatelessWidget {
  const ExercisesPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: ExerciseBrowser(
        top: const PageHead(),
        title: PageTitle(
          'Exercises',
          action: QuietAction(
            'New',
            glyph: Glyphs.plus,
            says: 'New exercise',
            () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const NewExercisePage())),
          ),
        ),
        onTap: (e) => openExercise(context, e.id),
      ),
    ),
  );
}
