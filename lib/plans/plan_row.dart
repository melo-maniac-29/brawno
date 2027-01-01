import 'package:fit_app/online/api.dart' show PlanStatus;
import 'package:fit_app/plans/plan_page.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/plans/wording.dart';
import 'package:fit_app/ui/dialogs.dart';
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

/// A plan in a list: its name, and in a line what it is for and how long a day takes.
class PlanRow extends StatelessWidget {
  const PlanRow(this.plan, {super.key, this.showPlace = false, this.byline = true, this.followed = false});
  final PlanCard plan;
  final bool showPlace, followed;

  /// Whether to say who made a published plan; not on that person's own page.
  final bool byline;

  String get under {
    if (followed) return 'This is your plan.';
    final published = plan.published;
    return [
      // First, so a cut line never hides it.
      if (published != null && published.status != PlanStatus.listed) '(${statusName(published.status)})',
      if (showPlace) '${placeName(plan.place)}.',
      if (published != null && byline) 'By ${plan.author}.',
      if (published == null) ?sentences(plan.about).firstOrNull,
      // Said from 10 on only: a small number says nothing.
      if (published != null && published.uses >= 10) '${thousands(published.uses)} people use it',
    ].join(' ');
  }

  @override
  Widget build(BuildContext context) => PlanLink(
    title: held(plan.title),
    under: under,
    value: '${plan.minutes} min',
    onTap: () => openPlan(context, plan),
  );
}

/// A one-day workout in a list: what it trains.
class WorkoutRow extends StatelessWidget {
  const WorkoutRow(this.plan, {super.key, required this.onTap, this.showPlace = false});
  final PlanCard plan;
  final VoidCallback onTap;
  final bool showPlace;

  String get under => [
    // How long it takes is part of its name.
    if (showPlace && !saysPlace(plan.title, plan.place)) placeName(plan.place),
    if (plan.published != null) 'By ${plan.author}' else ?_about,
  ].join('. ');

  String? get _about {
    final first = sentences(plan.about).firstOrNull ?? plan.muscles;
    return first.isEmpty ? null : first.replaceFirst(RegExp(r'\.$'), '');
  }

  @override
  Widget build(BuildContext context) => PlanLink(title: held(plan.title), under: under, minHeight: 72, onTap: onTap);
}
