import 'package:fit_app/library/exercise_browser.dart';
import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/library/new_exercise.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

class LibraryTab extends StatelessWidget {
  const LibraryTab({super.key});

  @override
  Widget build(BuildContext context) => Column(
    children: [
      TopBar(
        left: Text('Library', style: Theme.of(context).textTheme.headlineSmall),
        right: TextAction(
          'Create',
          () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const NewExercisePage())),
          end: true,
        ),
      ),
      Expanded(child: ExerciseBrowser(onTap: (e) => openExercise(context, e.id))),
    ],
  );
}
