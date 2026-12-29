import 'package:fit_app/plans/open_plan.dart';
import 'package:fit_app/plans/plan_row.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/plans/wording.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

const _pageSize = 20;

/// All plans, narrowed by place and days a week.
class PlansBrowser extends StatefulWidget {
  const PlansBrowser({super.key});

  @override
  State<PlansBrowser> createState() => _PlansBrowserState();
}

class _PlansBrowserState extends State<PlansBrowser> {
  Place? _place;
  int? _days;
  var _limit = _pageSize;

  void _filter(void Function() change) => setState(() {
    change();
    _limit = _pageSize;
  });

  @override
  Widget build(BuildContext context) => Loader(
    of: (_place, _days, _limit),
    load: () => plans.find((place: _place, days: _days), limit: _limit),
    builder: (context, found) {
      // They scroll with the list: with large text they would leave it no room.
      final top = [
        FilterRow<Place?>(
          {null: 'All', for (final p in Place.values) p: placeName(p)},
          _place,
          (place) => _filter(() => _place = place),
        ),
        FilterRow<int?>(
          {null: 'Any days', for (var d = 1; d <= 6; d++) d: d == 1 ? '1 day' : '$d days'},
          _days,
          (days) => _filter(() => _days = days),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextAction('Open a plan file', () => openPlanFile(context)),
          ),
        ),
      ];
      return ListView.builder(
        itemCount: top.length + found.plans.length + 1,
        itemBuilder: (context, i) {
          if (i < top.length) return top[i];
          if (i - top.length < found.plans.length) {
            final plan = found.plans[i - top.length];
            return PlanRow(plan, key: ValueKey(plan.id), showPlace: _place == null);
          }
          // The end has come into view.
          if (found.more && found.plans.length == _limit) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && found.plans.length == _limit) setState(() => _limit += _pageSize);
            });
          }
          return found.plans.isEmpty
              ? const Say('No plan like that yet. Try other days, or make your own routine.')
              : const SizedBox(height: 24);
        },
      );
    },
  );
}
