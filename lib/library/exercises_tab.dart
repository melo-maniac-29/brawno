import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_browser.dart';
import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/library/new_exercise.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:material_ui/material_ui.dart';

/// Every exercise, to look through or add to.
class ExercisesTab extends StatelessWidget {
  const ExercisesTab({super.key});

  @override
  Widget build(BuildContext context) => ExerciseBrowser(
    title: PageTitle(
      'Exercises',
      action: QuietAction(
        'New',
        says: 'New exercise',
        () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const NewExercisePage())),
      ),
    ),
    onSearching: (searching) => searchingExercises.value = searching,
    onTap: (e) => openExercise(context, e.id),
  );
}
