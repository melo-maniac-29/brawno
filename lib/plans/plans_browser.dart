import 'package:fit_app/plans/open_plan.dart';
import 'package:fit_app/plans/plan_row.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/plans/wording.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// All plans, narrowed by place and days a week, a page at a time.
class PlansBrowser extends StatefulWidget {
  const PlansBrowser({super.key});

  @override
  State<PlansBrowser> createState() => _PlansBrowserState();
}

class _PlansBrowserState extends State<PlansBrowser> {
  Place? _place;
  int? _days;

  /// The pages so far.
  final _plans = <PlanCard>[];
  final _seen = <String>{};

  /// Where the next page starts; null before the first one and after the last.
  String? _next;
  var _complete = false;
  var _loading = false;
  String? _failed;

  /// Goes up when the filter changes, so late answers are thrown away.
  var _asked = 0;

  @override
  void initState() {
    super.initState();
    _more();
  }

  Future<void> _more() async {
    if (_loading || _complete) return;
    final asked = _asked;
    final after = _next;
    setState(() {
      _loading = true;
      _failed = null;
    });
    PlanResults? page;
    String? failed;
    try {
      page = await plans.find((place: _place, days: _days), after: after);
    } on Object catch (e) {
      failed = errorText(e);
    }
    if (!mounted || asked != _asked) return;
    setState(() {
      _loading = false;
      _failed = failed;
      if (page == null) return;
      // A list that grew meanwhile may send a plan again.
      _plans.addAll(page.plans.where((p) => _seen.add(p.id)));
      _next = page.next;
      // The same place again would be asked for ever.
      _complete = page.next == null || page.next == after;
    });
  }

  void _filter(void Function() change) {
    setState(() {
      change();
      _asked++;
      _plans.clear();
      _seen.clear();
      _next = _failed = null;
      _complete = _loading = false;
    });
    _more();
  }

  @override
  Widget build(BuildContext context) {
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
      itemCount: top.length + _plans.length + 1,
      itemBuilder: (context, i) {
        if (i < top.length) return top[i];
        if (i - top.length < _plans.length) {
          final plan = _plans[i - top.length];
          return PlanRow(plan, key: ValueKey(plan.id), showPlace: _place == null);
        }
        return _end();
      },
    );
  }

  /// What follows the last plan. Coming into view, it asks for the next page.
  Widget _end() {
    if (_failed case final reason?) return ErrorNote(reason, _more);
    if (!_complete && !_loading) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _more() : null);
    return _complete && _plans.isEmpty
        ? const Say('No plan like that yet. Try other days, or make your own routine.')
        : const SizedBox(height: 24);
  }
}
