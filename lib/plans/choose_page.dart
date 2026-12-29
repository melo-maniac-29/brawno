import 'package:fit_app/plans/plan_row.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/plans/wording.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// The weeks that fit a place and a number of days, to pick one from, or to make one's own.
class ChoosePage extends StatelessWidget {
  const ChoosePage({super.key, required this.place, required this.days, required this.onOwn});
  final Place place;
  final int days;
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
    final words = 'Pick a week ${placeWords(place)}.';
    return ListView(
      children: [
        Say(words),
        if (shown != days)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text('There is no week with ${plural(days, 'day')} here yet. These have ${plural(shown, 'day')}.'),
          ),
        if (found.isEmpty) const Say('There are no plans here yet. Make your own.'),
        for (final plan in found) PlanRow(plan),
      ],
    );
  }
}
