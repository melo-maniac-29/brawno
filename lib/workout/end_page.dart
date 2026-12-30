/// The two ends of a workout: all of it done, and nothing in it yet.
library;

import 'package:fit_app/ui/format.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/set_page.dart';
import 'package:fit_app/workout/workout_page.dart';
import 'package:material_ui/material_ui.dart';

class _End extends StatelessWidget {
  const _End({required this.header, required this.title, required this.line, required this.button, this.action});
  final Widget header, button;
  final String title, line;
  final Widget? action;

  @override
  Widget build(BuildContext context) => WorkoutFrame(
    header: header,
    body: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          readAt(1, Lean(title, AppType.day, header: true)),
          const SizedBox(height: 20),
          readAt(2, Text(line, style: AppType.say)),
        ],
      ),
    ),
    foot: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), child: readAt(1, button)),
        if (action case final action?) Center(child: readAt(2, action)),
        const SizedBox(height: 12),
      ],
    ),
  );
}

/// After the last Done. With nothing done, all that there was has been left out.
class AllDonePage extends StatelessWidget {
  const AllDonePage(this.actions, {super.key, required this.last, required this.undo});
  final WorkoutActions actions;

  /// The exercise the header names.
  final WorkoutExercise last;
  final bool undo;

  @override
  Widget build(BuildContext context) {
    final workout = live.workout!;
    final work = workout.exercises.where((e) => e.section == Section.workout);
    final sets = (work.isEmpty ? workout.exercises : work).expand((e) => e.sets);
    final done = sets.where((s) => s.doneAtMs != null).length;
    final any = workout.exercises.any((e) => e.sets.any((s) => s.doneAtMs != null));
    final minutes = live.elapsed.inMinutes;
    return _End(
      header: WorkoutHeader(actions, undo: undo, right: placeButton(actions, workout, last)),
      title: any ? 'All done' : 'Nothing left',
      line: any ? '${plural(done, 'set')} in ${minutes < 1 ? 1 : minutes} min' : 'All of it is left out today.',
      button: any
          ? BigButton('Finish', actions.finish, tall: true)
          : BigButton('Add an exercise', actions.addExercises, tall: true),
      action: any ? QuietAction('Add an exercise', actions.addExercises) : null,
    );
  }
}

class EmptyPage extends StatelessWidget {
  const EmptyPage(this.actions, {super.key});
  final WorkoutActions actions;

  @override
  Widget build(BuildContext context) => _End(
    header: WorkoutHeader(actions, undo: false, right: QuietAction('Discard', actions.discard)),
    title: 'What are you doing first?',
    line: 'Next time, your weights will be waiting.',
    button: BigButton('Add an exercise', actions.addExercises, tall: true),
  );
}
