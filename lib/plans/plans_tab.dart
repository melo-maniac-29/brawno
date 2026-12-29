import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_browser.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/published.dart';
import 'package:fit_app/plans/mine.dart';
import 'package:fit_app/plans/paged_plans.dart';
import 'package:fit_app/plans/plan_row.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/plans/wording.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:flutter/services.dart';
import 'package:fit_app/week/week_page.dart';
import 'package:fit_app/workout/routine_editor.dart';
import 'package:material_ui/material_ui.dart';

/// Whole weeks, one-day workouts and the person's own, each a part of one tab.
class PlansTab extends StatefulWidget {
  const PlansTab({super.key});

  @override
  State<PlansTab> createState() => _PlansTabState();
}

class _PlansTabState extends State<PlansTab> {
  Place? _place;
  int? _days, _minutes;
  String? _muscle;

  /// Words of a title, asked for on pressing the keyboard's search. Only with published plans.
  String? _search;
  final _typed = TextEditingController();

  late final _everyone = online == null ? null : WithPublished(online!, plans);
  late final _published = online == null ? null : WithPublished(online!, const _NoPlans());

  /// Only the published ones: after all the shipped plans they are a long way down.
  var _people = false;

  Plans? get _source => _people ? _published : _everyone;

  Widget _peopleChip() => SlantButton('From people', () => setState(() => _people = !_people), chosen: _people);

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  /// The parts seen so far, which stay as they were left.
  final _seen = <PlansPart>{};

  Future<void> _makeOne() async {
    final week = await chooseOption<bool>(
      context,
      title: 'Make one',
      options: const [
        (true, Icons.calendar_view_week_outlined, 'A week', 'Monday to Sunday'),
        (false, Icons.fitness_center, 'A workout', 'Exercises and sets for one day'),
      ],
    );
    if (week == null || !mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => week
            ? WeekPage(
                draft: Week(id: 0, name: 'My week', days: List.filled(7, null), active: false),
              )
            : const RoutineEditor(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: plansPart,
    builder: (context, part, _) => online == null
        ? _body(context, part)
        : ListenableBuilder(listenable: online!, builder: (context, _) => _body(context, part)),
  );

  Widget _searchField() => Padding(
    padding: const EdgeInsets.fromLTRB(24, 16, 24, 4),
    child: TextField(
      controller: _typed,
      textInputAction: TextInputAction.search,
      inputFormatters: [LengthLimitingTextInputFormatter(100)],
      onSubmitted: (text) => setState(() => _search = text.trim().isEmpty ? null : text.trim()),
      decoration: InputDecoration(
        labelText: 'Search plans',
        prefixIcon: const Icon(Icons.search),
        suffixIcon: _search == null
            ? null
            : IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.close),
                onPressed: () => setState(() {
                  _typed.clear();
                  _search = null;
                }),
              ),
      ),
    ),
  );

  Widget _body(BuildContext context, PlansPart part) {
    _seen.add(part);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageTop(
          title: 'Plans',
          action: SlantButton('Make one', _makeOne, icon: Icons.add),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Wrap(
            spacing: 24,
            children: [
              for (final (value, name) in const [
                (PlansPart.week, 'Whole week'),
                (PlansPart.day, 'One day'),
                (PlansPart.mine, 'Mine'),
              ])
                _Part(name, chosen: part == value, onTap: () => plansPart.value = value),
            ],
          ),
        ),
        Expanded(
          child: IndexedStack(
            index: part.index,
            sizing: StackFit.expand,
            children: [
              for (final value in PlansPart.values)
                if (value == part || _seen.contains(value))
                  TickerMode(enabled: value == part && TickerMode.valuesOf(context).enabled, child: _part(value))
                else
                  const SizedBox(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _part(PlansPart part) => switch (part) {
    PlansPart.week => PagedPlans(
      key: ValueKey((online?.lists, _people)),
      source: _source,
      filter: planFilter(place: _place, days: _days, search: _search),
      empty: 'No plan like that yet. Try other days, or make your own.',
      leading: [
        if (online != null) _searchField(),
        _chips([
          if (online != null) _peopleChip(),
          _placeChip(),
          _chip<int>('Days a week', 'Any days', _days, {
            for (var d = 2; d <= 6; d++) d: '$d days',
          }, (days) => _days = days),
        ]),
      ],
      row: (plan) => PlanRow(plan, showPlace: _place == null),
    ),
    PlansPart.day => PagedPlans(
      key: ValueKey((online?.lists, _people)),
      source: _source,
      filter: planFilter(oneDay: true, place: _place, muscle: _muscle, minutes: _minutes, search: _search),
      empty: 'No workout like that yet. Try more time or another muscle.',
      leading: [
        if (online != null) _searchField(),
        _chips([
          if (online != null) _peopleChip(),
          _chip<String>('Muscle', 'Any muscle', _muscle, {for (final g in muscleGroups) g: g}, (m) => _muscle = m),
          _chip<int>(
            'Time',
            'Any time',
            _minutes,
            {
              for (final m in [15, 20, 30, 45, 60]) m: '$m min',
            },
            (minutes) => _minutes = minutes,
            says: (m) => 'Up to $m min',
          ),
          _placeChip(),
        ]),
      ],
      row: (plan) => Builder(
        builder: (context) => WorkoutRow(plan, showPlace: _place == null, onTap: () => openPlan(context, plan)),
      ),
    ),
    PlansPart.mine => const Mine(),
  };

  Widget _placeChip() => _chip<Place>('Place', 'Any place', _place, {
    for (final p in Place.values) p: placeName(p),
  }, (place) => _place = place);

  Widget _chips(List<Widget> chips) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
    child: Row(spacing: 8, children: chips),
  );

  /// One filter: what is chosen, opening the choices. [any] is nothing chosen.
  Widget _chip<T extends Object>(
    String title,
    String any,
    T? chosen,
    Map<T, String> choices,
    ValueChanged<T?> update, {
    String Function(T)? says,
  }) => SlantButton(chosen == null ? any : choices[chosen]!, () async {
    // Wrapped, so that choosing "any" is told from closing the sheet.
    final picked = await choose<(T?,)>(
      context,
      title,
      [(any, (null,)), for (final MapEntry(:key, :value) in choices.entries) (says?.call(key) ?? value, (key,))],
      current: (chosen,),
    );
    if (mounted && picked != null) setState(() => update(picked.$1));
  }, trailing: Icons.expand_more);
}

/// One part of the tab, underlined when it is shown.
class _Part extends StatelessWidget {
  const _Part(this.name, {required this.chosen, required this.onTap});
  final String name;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final style = Theme.of(context).textTheme.titleSmall!;
    return Semantics(
      button: true,
      selected: chosen,
      inMutuallyExclusiveGroup: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: chosen ? c.ink : Colors.transparent, width: 3)),
          ),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Text(name, style: style.copyWith(color: chosen ? c.ink : c.dim)),
          ),
        ),
      ),
    );
  }
}

class _NoPlans implements Plans {
  const _NoPlans();

  @override
  Future<PlanResults> find(PlanFilter filter, {String? after, int limit = 20}) async =>
      (plans: <PlanCard>[], next: null);
}
