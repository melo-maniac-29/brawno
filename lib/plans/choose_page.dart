import 'package:fit_app/plans/plan_page.dart';
import 'package:fit_app/plans/plan_row.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/plans/wording.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// The plans that fit a place and a number of days, to pick one from, or to make one's own.
class ChoosePage extends StatelessWidget {
  const ChoosePage({super.key, required this.place, required this.days, required this.drafts, required this.onOwn});
  final Place place;
  final int days;
  final Map<String, List<Draft>> drafts;
  final VoidCallback onOwn;

  @override
  Widget build(BuildContext context) {
    final back = TopBar(left: TextAction('Back', () => Navigator.maybePop(context)));
    return Scaffold(
      body: SafeArea(
        child: Settle(
          child: Column(
            children: [
              back,
              Expanded(
                child: Loader(
                  load: () => plansFor(plans, place, days),
                  builder: (context, found) => _list(context, found.plans, found.days),
                ),
              ),
              Padding(padding: const EdgeInsets.fromLTRB(24, 8, 24, 16), child: TextAction('Make my own', onOwn)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _list(BuildContext context, List<PlanCard> found, int shown) {
    final c = context.colors;
    final words = shown == 1
        ? 'day a week ${placeWords(place)}. Pick a plan.'
        : 'days a week ${placeWords(place)}. Pick a plan.';
    return ListView(
      children: [
        if (shown != days)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
            child: Text(
              'There is no plan for ${plural(days, 'day')} a week here yet. These are for ${plural(shown, 'day')}.',
              style: TextStyle(color: c.ink),
            ),
          ),
        if (found.isEmpty)
          const Say('There are no plans here yet. Make your own.')
        else
          GiantCount(shown, words, says: '$shown $words'),
        for (final plan in found) PlanRow(plan, drafts: drafts),
      ],
    );
  }
}
