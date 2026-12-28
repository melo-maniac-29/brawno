import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/open_workout.dart';
import 'package:material_ui/material_ui.dart';

/// The bar above the tabs while a workout is running. Nothing is discarded from here.
class RunningBar extends StatelessWidget {
  const RunningBar({super.key});

  @override
  Widget build(BuildContext context) => LiveBuilder(
    builder: (context) {
      final workout = live.workout;
      if (workout == null) return const SizedBox();
      final c = context.colors;
      final text = Theme.of(context).textTheme;
      final left = live.restLeft;
      final exercise = live.current?.$1.exercise.name;
      return Semantics(
        button: true,
        hint: 'Opens the workout',
        child: Material(
          color: c.up,
          child: InkWell(
            onTap: () => openWorkout(context),
            child: Container(
              constraints: const BoxConstraints(minHeight: 56),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: c.line)),
              ),
              // A bar, not a page: very large text would hide the tab above it.
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.4,
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${workout.name} ${formatClock(live.elapsed)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.titleSmall,
                          ),
                          if (exercise != null)
                            Text(
                              exercise,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.bodySmall!.copyWith(color: c.dim),
                            ),
                        ],
                      ),
                    ),
                    if (left != null) ...[
                      const SizedBox(width: 12),
                      Text(
                        'Rest ${formatClock(Duration(seconds: (left.inMilliseconds / 1000).ceil()))}',
                        style: text.titleSmall!.copyWith(color: c.hotText),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
