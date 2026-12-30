import 'package:fit_app/plans/paged_plans.dart';
import 'package:fit_app/plans/plan_row.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/plans/wording.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/rows.dart';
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
                  after: _Gentler(place, days),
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

/// One quiet row to the gentler week, where the list above does not have it.
class _Gentler extends StatefulWidget {
  const _Gentler(this.place, this.days);
  final Place place;
  final int days;

  @override
  State<_Gentler> createState() => _GentlerState();
}

class _GentlerState extends State<_Gentler> {
  late final _found = gentlerWeek(widget.place, widget.days);

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _found,
    builder: (context, found) {
      final plan = found.data;
      if (plan == null) return const SizedBox(height: 24);
      return Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 24),
        child: DayRow(
          name: widget.place == Place.gym ? 'New to the gym?' : 'Older or unsteady?',
          under: plan.title,
          trailing: Icons.chevron_right,
          onTap: () => openPlan(context, plan),
        ),
      );
    },
  );
}
