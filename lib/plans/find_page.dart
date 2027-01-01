/// Finding a plan: ours, and with the online part other people's after them.
library;

import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/published.dart';
import 'package:fit_app/plans/paged_plans.dart';
import 'package:fit_app/plans/plan_row.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/plans/wording.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/week/week.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The filters that fit what [plan] has: where it is done, and on how many days.
Future<(Place?, int?)> filtersFor(Week plan) async {
  final ours = (await shippedPlans.find(planFilter(), limit: 1000)).plans;
  // Where it is done is known only of a plan that still has the name of one of ours.
  final place = ours.where((p) => p.title == plan.name).firstOrNull?.place;
  final days = plan.days.nonNulls.length;
  if (days == 0) return (place, null);
  return (
    place,
    nearestDays([
      for (final p in ours)
        if (place == null || p.place == place) p.days,
    ], days),
  );
}

class FindPage extends StatefulWidget {
  const FindPage({super.key});

  @override
  State<FindPage> createState() => _FindPageState();
}

class _FindPageState extends State<FindPage> {
  Place? _place;
  int? _days;
  Week? _following;
  var _ready = false;

  @override
  void initState() {
    super.initState();
    _begin();
  }

  /// The filters begin with what one's plan has now, so the first list is short and fits.
  Future<void> _begin() async {
    try {
      await _filtersOfPlan();
    } on Object {
      // Without what is needed to choose them, no filter is set.
    }
    if (mounted) setState(() => _ready = true);
  }

  Future<void> _filtersOfPlan() async {
    final plan = _following = await activeWeek();
    if (plan == null) return;
    final (place, days) = await filtersFor(plan);
    _place = place;
    _days = days;
  }

  bool _follows(PlanCard card) {
    final plan = _following;
    return plan != null && plan.name == card.title && listedDays(plan.days, card.week);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PageHead(),
          if (_ready)
            Expanded(
              child: online == null
                  ? _list(null)
                  : ListenableBuilder(listenable: online!, builder: (context, _) => _list(online!.lists)),
            ),
        ],
      ),
    ),
  );

  Widget _list(Object? lists) => SearchablePlans(
    key: ValueKey(lists),
    title: 'Find a plan',
    filter: (search) => planFilter(place: _place, days: _days, search: search),
    empty: 'No plan like that yet.',
    filtered: _place != null || _days != null,
    showAll: () => setState(() {
      _place = null;
      _days = null;
    }),
    filters: [
      PlanFilterButton<Place>('Place', 'Any place', _place, {
        for (final p in Place.values) p: placeName(p),
      }, (place) => setState(() => _place = place)),
      PlanFilterButton<int>('Days a week', 'Any days', _days, {
        for (var d = 2; d <= 6; d++) d: '$d days',
      }, (days) => setState(() => _days = days)),
    ],
    row: (plan) => PlanRow(plan, showPlace: _place == null, followed: _follows(plan)),
  );
}

/// A title, with the online part a field to search by name, the filters and the plans that fit.
class SearchablePlans extends StatefulWidget {
  const SearchablePlans({
    super.key,
    required this.title,
    required this.filter,
    required this.filters,
    required this.row,
    required this.empty,
    required this.showAll,
    required this.filtered,
    this.last,
    this.before = const [],
  });

  /// Under the title, over the search and the filters.
  final List<Widget> before;

  /// Whether any of [filters] is set.
  final bool filtered;
  final String title, empty;
  final PlanFilter Function(String? search) filter;
  final List<Widget> filters;
  final Widget Function(PlanCard plan) row;

  /// Takes every filter off.
  final VoidCallback showAll;

  /// After the last plan.
  final Widget? last;

  @override
  State<SearchablePlans> createState() => _SearchablePlansState();
}

class _SearchablePlansState extends State<SearchablePlans> {
  final _typed = TextEditingController();

  /// Words of a title, asked for on pressing the keyboard's search.
  String? _search;

  late final _source = online == null ? null : WithPublished(online!, plans);

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  void _clear() {
    _typed.clear();
    setState(() => _search = null);
  }

  @override
  Widget build(BuildContext context) => PagedPlans(
    source: _source,
    filter: widget.filter(_search),
    empty: widget.empty,
    heading: 'From other people',
    under: 'Nobody has checked these.',
    emptyAction: QuietAction('Show all again', () {
      _clear();
      widget.showAll();
    }),
    last: widget.last,
    nobody: widget.filtered || _search != null ? 'Nobody has shared one like this yet.' : 'Nobody has shared one yet.',
    leading: [
      PageTitle(widget.title),
      ...widget.before,
      if (online != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
          child: TextField(
            controller: _typed,
            textInputAction: TextInputAction.search,
            inputFormatters: [LengthLimitingTextInputFormatter(100)],
            onSubmitted: (text) => setState(() => _search = text.trim().isEmpty ? null : text.trim()),
            decoration: InputDecoration(
              labelText: 'Search by name',
              prefixIcon: const Center(widthFactor: 1, child: Glyph(Glyphs.search)),
              suffixIcon: _search == null
                  ? null
                  : IconButton(tooltip: 'Clear search', icon: const Glyph(Glyphs.close), onPressed: _clear),
            ),
          ),
        ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Wrap(spacing: 24, children: widget.filters),
      ),
    ],
    row: widget.row,
  );
}

/// One filter: what is chosen, opening the choices. [any] is nothing chosen.
class PlanFilterButton<T extends Object> extends StatelessWidget {
  const PlanFilterButton(this.title, this.any, this.chosen, this.choices, this.update, {super.key, this.says});
  final String title, any;
  final T? chosen;
  final Map<T, String> choices;
  final ValueChanged<T?> update;

  /// A choice in the list, where it says more than on the button.
  final String Function(T)? says;

  Future<void> _choose(BuildContext context) async {
    // Wrapped, so that choosing "any" is told from closing the sheet.
    final picked = await choose<(T?,)>(
      context,
      title,
      [(any, (null,)), for (final MapEntry(:key, :value) in choices.entries) (says?.call(key) ?? value, (key,))],
      current: (chosen,),
    );
    if (context.mounted && picked != null) update(picked.$1);
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      onTap: () => _choose(context),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            Flexible(child: Text(chosen == null ? any : choices[chosen]!, style: AppType.weight(650, 17))),
            Glyph(Glyphs.down, size: 14, color: context.colors.dim),
          ],
        ),
      ),
    ),
  );
}
