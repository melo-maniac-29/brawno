/// One workout for today, without a plan.
library;

import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_browser.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/plans/find_page.dart';
import 'package:fit_app/plans/plan_row.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/plans/wording.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/workout/open_workout.dart';
import 'package:material_ui/material_ui.dart';

class SinglePage extends StatefulWidget {
  const SinglePage({super.key});

  @override
  State<SinglePage> createState() => _SinglePageState();
}

class _SinglePageState extends State<SinglePage> {
  Place? _place;
  int? _minutes;
  String? _muscle;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PageHead(),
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
    title: 'Do a single workout',
    filter: (search) => planFilter(oneDay: true, place: _place, muscle: _muscle, minutes: _minutes, search: search),
    empty: 'No workout like that yet.',
    filtered: _place != null || _minutes != null || _muscle != null,
    showAll: () => setState(() {
      _place = null;
      _minutes = null;
      _muscle = null;
    }),
    filters: [
      PlanFilterButton<int>('Time', 'Any time', _minutes, {
        for (final m in [15, 20, 30, 45, 60]) m: 'Up to $m min',
      }, (minutes) => setState(() => _minutes = minutes)),
      PlanFilterButton<String>('Muscle', 'Any muscle', _muscle, {
        for (final g in muscleGroups) g: groupName(g),
      }, (muscle) => setState(() => _muscle = muscle)),
      PlanFilterButton<Place>('Place', 'Any place', _place, {
        for (final p in Place.values) p: placeName(p),
      }, (place) => setState(() => _place = place)),
    ],
    row: (plan) => Builder(
      builder: (context) => WorkoutRow(plan, showPlace: _place == null, onTap: () => openPlan(context, plan)),
    ),
    last: Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: QuietAction('Start with nothing in it', () {
          final navigator = Navigator.of(context);
          openWorkout(context, onRunning: () => goHome(navigator));
        }),
      ),
    ),
  );
}
