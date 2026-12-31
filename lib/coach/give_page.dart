/// "A plan for Meera": the trainer's own plans and the ones to find, as on "Find a plan", with
/// another end. It comes back with the plan to give, or nothing.
library;

import 'package:fit_app/plans/find_page.dart';
import 'package:fit_app/plans/plan_page.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/plans/wording.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/week/day_sheet.dart';
import 'package:fit_app/week/week.dart';
import 'package:material_ui/material_ui.dart';

typedef _Own = ({List<Week> weeks, Map<int, Routine> routines});

/// [title] with the next number after it, within the 80 letters a plan's name may have.
String secondName(String title) {
  // A number of three digits or more is a year or a distance, not a count.
  final numbered = RegExp(r'^(.*) (\d{1,2})$').firstMatch(title);
  var name = (numbered?[1] ?? title).characters;
  final number = ' ${numbered == null ? 2 : int.parse(numbered[2]!) + 1}';
  // The service counts code points; a letter is left out whole.
  while (name.toString().runes.length + number.length > 80) {
    name = name.skipLast(1);
  }
  return '${name.toString().trimRight()}$number';
}

class GivePage extends StatefulWidget {
  const GivePage(this.name, {super.key, this.current});
  final String name;

  /// The plan they follow now.
  final Week? current;

  @override
  State<GivePage> createState() => _GivePageState();
}

class _GivePageState extends State<GivePage> {
  Place? _place;
  int? _days;

  @override
  void initState() {
    super.initState();
    _begin();
  }

  /// The filters begin with what their plan has now, as "Find a plan" does with one's own.
  Future<void> _begin() async {
    final current = widget.current;
    if (current == null) return;
    try {
      final (place, days) = await filtersFor(current);
      if (mounted) {
        setState(() {
          _place = place;
          _days = days;
        });
      }
    } on Object {
      // Without what is needed to choose them, no filter is set.
    }
  }

  /// The trainer's own plans with a workout in them; read once.
  late final Future<_Own> _own = () async {
    final weeks = await store.weeks();
    final routines = (await loadRoutines()).byId;
    return (
      weeks: [
        for (final week in weeks)
          if (week.days.any((d) => routines[d] != null)) week,
      ],
      routines: routines,
    );
  }();

  /// [plan], under another name where it has that of theirs: a plan of the same name would be
  /// theirs changed, and theirs is to be kept.
  Plan _beside(Plan plan) {
    if (widget.current?.name != plan.title) return plan;
    return Plan(
      title: secondName(plan.title),
      about: plan.about,
      author: plan.author,
      place: plan.place,
      days: plan.days,
      week: plan.week,
      routines: plan.routines,
    );
  }

  Future<void> _ask(Plan chosen) async {
    final current = widget.current;
    final plan = _beside(chosen);
    final name = widget.name;
    final answer = await confirmReplace(
      context,
      title: 'Give $name this plan?',
      body: [
        '“${held(plan.title)}” starts when $name’s phone is next connected.',
        if (current != null) '“${current.name}” is kept in $name’s plans. What $name did stays.',
      ].join('\n\n'),
      action: 'Give it',
    );
    if (answer == Take.now && mounted) Navigator.pop(context, plan);
  }

  Widget _row(String title, String under, Future<Plan> Function() open) => PlanLink(
    title: title,
    under: under,
    minHeight: 72,
    onTap: () async {
      Plan? plan;
      if (!await attempt(context, () async => plan = await open()) || !mounted) return;
      await _ask(plan!);
    },
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PageHead(),
          Expanded(
            child: Loader(load: () => _own, builder: _list),
          ),
        ],
      ),
    ),
  );

  Widget _list(BuildContext context, _Own own) => SearchablePlans(
    title: 'A plan for ${widget.name}',
    before: [
      if (own.weeks.isNotEmpty) ...[
        const SectionTitle('Your plans'),
        for (final week in own.weeks) _row(week.name, daysOf(week.days)!, () async => weekPlan(week, own.routines)),
      ],
      const SectionTitle('Ready plans'),
    ],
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
    row: (card) => _row(
      held(card.title),
      widget.current?.name == card.title ? '${widget.name} follows this one' : '${card.minutes} min a day',
      card.open,
    ),
  );
}

/// A saved plan as one to give.
Plan weekPlan(Week week, Map<int, Routine> routines) {
  final used = <int>[];
  final days = [
    for (final id in week.days)
      if (routines[id] == null) null else used.contains(id) ? used.indexOf(id!) : (used..add(id!)).length - 1,
  ];
  return Plan(
    title: week.name,
    about: '',
    author: '',
    place: Place.gym,
    days: days.nonNulls.length,
    week: days,
    routines: [for (final id in used) routines[id]!],
  );
}
