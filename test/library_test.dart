import 'package:fit_app/library/exercise_picker.dart';
import 'package:fit_app/library/library_tab.dart';
import 'package:fit_app/library/new_exercise.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/ui/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'library_support.dart';
import 'support.dart';

void main() {
  useRealStore();
  useFakeClips();

  Widget tab() => const Scaffold(body: LibraryTab());

  testWidgets('searches all words and filters by group, building lazily', (tester) async {
    await tester.show(tab());
    expect(find.text('Search 680 exercises'), findsOneWidget);
    expect(find.byType(ExerciseImage).evaluate().length, lessThan(30));
    await tester.enterText(find.byType(TextField), 'press bench dumbbell');
    await tester.answer();
    expect(find.text('Dumbbell bench press'), findsOneWidget);

    await tester.hit(find.text('Legs'));
    expect(find.text('Dumbbell bench press'), findsNothing);
    expect(find.textContaining('Nothing found'), findsOneWidget);
  });

  testWidgets('a picker counts what was chosen and returns it in that order', (tester) async {
    List<String>? chosen;
    await tester.show(
      Builder(
        builder: (context) =>
            TextButton(onPressed: () async => chosen = await pickExercises(context), child: const Text('open')),
      ),
    );
    await tester.hit(find.text('open'));
    await tester.enterText(find.byType(TextField), 'dumbbell bench press');
    await tester.answer();
    await tester.hit(find.text('Dumbbell bench press'));
    expect(find.text('Add 1 exercise'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'machine seated cable row');
    await tester.answer();
    await tester.hit(find.text('Machine seated cable row'));
    await tester.hit(find.text('Add 2 exercises'));
    expect(chosen, [bench, row]);
  });

  testWidgets('a single picker returns at once, and going back returns nothing', (tester) async {
    final chosen = <List<String>>[];
    await tester.show(
      Builder(
        builder: (context) => TextButton(
          onPressed: () async => chosen.add(await pickExercises(context, single: true)),
          child: const Text('open'),
        ),
      ),
    );
    await tester.hit(find.text('open'));
    await tester.hit(find.text('Cancel'));
    await tester.hit(find.text('open'));
    await tester.enterText(find.byType(TextField), 'dumbbell bench press');
    await tester.answer();
    await tester.hit(find.text('Dumbbell bench press'));
    expect(chosen, [
      <String>[],
      [bench],
    ]);
  });

  testWidgets('a new exercise needs a name, then is saved with its movement', (tester) async {
    await tester.show(const NewExercisePage());
    await tester.hit(find.text('Save'));
    expect(find.text('Give the exercise a name'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Dumbbell bench press, slow');
    await tester.answer();
    await tester.hit(find.text('Reps only'));
    await tester.hit(find.bySemanticsLabel('Borrow Dumbbell bench press'));
    await tester.hit(find.text('Save'));
    final saved = (await tester.core(() => store.exercises(search: 'slow'))).single;
    expect(saved.clipId, bench);
    expect(saved.muscles.single.name, 'Chest');
    expect(saved.kind.name, 'bodyweightReps');
  });

  testWidgets('nothing overflows with text at 200%', (tester) async {
    await tester.show(tab(), textScale: 2);
    expect(tester.takeException(), isNull);
    await tester.show(const NewExercisePage(), textScale: 2, dark: false);
    expect(tester.takeException(), isNull);
  });
}
