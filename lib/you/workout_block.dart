import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// One finished workout: name, when and how long, and its exercises standing on a line.
class WorkoutBlock extends StatelessWidget {
  const WorkoutBlock(this.summary, {super.key, required this.now, required this.onTap});
  final WorkoutSummary summary;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.only(bottom: 16),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: context.colors.line)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(summary.name, style: Theme.of(context).textTheme.titleMedium),
                    Text(
                      '${relativeDay(dayOf(summary.startedMs), now)}, '
                      '${minutesText(Duration(milliseconds: summary.endedMs - summary.startedMs))}',
                      style: TextStyle(color: context.colors.dim),
                    ),
                  ],
                ),
              ),
              ExerciseLine(summary.exerciseIds.take(6).toList(), height: 88),
            ],
          ),
        ),
      ),
    ),
  );
}
