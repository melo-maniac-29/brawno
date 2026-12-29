import 'package:fit_app/plans/paged_plans.dart';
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
    const back = PageTop(back: true);
    return Scaffold(
      body: SafeArea(
        child: Settle(
          child: Column(
            children: [
              back,
              Expanded(
                child: PagedPlans(
                  filter: planFilter(place: place, near: days),
                  leading: [Say('Pick a week ${placeWords(place)}.')],
                  note: (first) => first.days == days
                      ? null
                      : Padding(
                          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                          child: Text(
                            'There is no week with ${plural(days, 'day')} here yet. '
                            'These have ${plural(first.days, 'day')}.',
                          ),
                        ),
                  empty: 'There are no plans here yet. Make your own.',
                  row: PlanRow.new,
                ),
              ),
              Padding(padding: const EdgeInsets.fromLTRB(24, 8, 24, 16), child: TextAction('Make my own', onOwn)),
            ],
          ),
        ),
      ),
    );
  }
}
