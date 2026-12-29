import 'package:fit_app/online/api.dart' show PlanStatus;
import 'package:fit_app/plans/plan_page.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/plans/wording.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/rows.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/week/week_strip.dart';
import 'package:material_ui/material_ui.dart';

/// Opens a plan's page.
Future<void> openPlan(BuildContext context, PlanCard plan) async {
  // A second tap, before the next page has covered this one.
  if (!ModalRoute.of(context)!.isCurrent) return;
  await attempt(context, () async {
    final full = await plan.open();
    if (!context.mounted || !ModalRoute.of(context)!.isCurrent) return;
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => PlanPage(full, published: plan.published)));
  });
}

/// A whole week in a list: its name, who made it, a picture and the days it is trained on.
class PlanRow extends StatelessWidget {
  const PlanRow(this.plan, {super.key, this.showPlace = false, this.byline = true});
  final PlanCard plan;
  final bool showPlace;

  /// Whether to say who made it; not on that person's own page.
  final bool byline;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final under = [
      if (showPlace) placeName(plan.place),
      daysAWeek(plan.days),
      if (byline && plan.author.isNotEmpty) 'by ${plan.author}',
      if (plan.published case final p? when p.uses > 0) trainWithIt(p.uses),
      if (plan.published case final p? when p.status != PlanStatus.listed) statusName(p.status),
    ].join(', ');
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: () => openPlan(context, plan),
          child: Container(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: c.line)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [
                Row(
                  spacing: 12,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(plan.title, style: text.headlineSmall),
                          Text(under, style: text.bodySmall!.copyWith(color: c.dim)),
                        ],
                      ),
                    ),
                    // Large text needs the whole width.
                    if (!isBigText(context)) rowPicture(plan.picture, width: 96, height: 72),
                  ],
                ),
                DayBars(plan.week),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A one-day workout in a list: what it trains.
class WorkoutRow extends StatelessWidget {
  const WorkoutRow(this.plan, {super.key, required this.onTap, this.showPlace = false});
  final PlanCard plan;
  final VoidCallback onTap;
  final bool showPlace;

  @override
  Widget build(BuildContext context) => DayRow(
    name: plan.title,
    under: [
      // How long it takes is part of its name.
      if (showPlace) placeName(plan.place),
      if (plan.muscles.isNotEmpty) plan.muscles,
      if (plan.published != null) 'By ${plan.author}',
    ].join('. '),
    picture: plan.picture,
    pictureFirst: true,
    trailing: Icons.chevron_right,
    onTap: onTap,
  );
}
