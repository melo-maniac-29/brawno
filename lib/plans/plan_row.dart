import 'package:fit_app/plans/plan_page.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/plans/wording.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// One plan in a list: its title, how often and how long, and some of its exercises moving.
class PlanRow extends StatelessWidget {
  const PlanRow(this.plan, {super.key, this.showPlace = false, this.drafts});
  final PlanCard plan;
  final bool showPlace;

  /// Keeps the changes made on the plan's page while going back and forth.
  final Map<String, List<Draft>>? drafts;

  Future<void> _open(BuildContext context) async {
    // A second tap, before the next page has covered this one.
    if (!ModalRoute.of(context)!.isCurrent) return;
    await attempt(context, () async {
      final full = await plan.open();
      if (!context.mounted || !ModalRoute.of(context)!.isCurrent) return;
      final kept = drafts?.putIfAbsent(plan.id, () => draftsOf(full));
      await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => PlanPage(full, drafts: kept)));
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final under = [if (showPlace) placeName(plan.place), daysAWeek(plan.days), 'about ${plan.minutes} min'].join(', ');
    return MergeSemantics(
      child: Ruled(
        onTap: () => _open(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(plan.title, style: text.titleMedium!.copyWith(fontWeight: FontWeight.w700)),
              Text(under, style: text.bodyMedium!.copyWith(color: context.colors.dim)),
              const SizedBox(height: 8),
              ExcludeSemantics(child: ExerciseLine(plan.moving, height: 100, padding: EdgeInsets.zero)),
            ],
          ),
        ),
      ),
    );
  }
}
