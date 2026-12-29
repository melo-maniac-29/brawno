import 'package:fit_app/library/wording.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/open_workout.dart';
import 'package:fit_app/workout/routine_page.dart';
import 'package:material_ui/material_ui.dart';

/// One of the person's routines: what is in it, and its own start.
class RoutineRow extends StatelessWidget {
  const RoutineRow(this.routine, {super.key, required this.exercises});
  final Routine routine;
  final Map<String, Exercise> exercises;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(routine.name, style: text.headlineSmall!.copyWith(fontSize: 22)),
        const SizedBox(height: 4),
        Text(
          routine.exercises.isEmpty
              ? 'No exercises'
              : [for (final e in mainPart(routine)) exercises[e.exerciseId]!.name].join(', '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: text.bodySmall!.copyWith(color: context.colors.dim),
        ),
      ],
    );
    final start = SlantButton(
      'Start',
      () => openWorkout(context, routineId: routine.id),
      semanticLabel: 'Start ${routine.name}',
    );
    return Ruled(
      minHeight: 88,
      onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => RoutinePage(routine.id))),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: isBigText(context)
            ? Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [words, start])
            : Row(
                spacing: 16,
                children: [
                  Expanded(child: words),
                  start,
                ],
              ),
      ),
    );
  }
}
