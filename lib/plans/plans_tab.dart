import 'package:fit_app/library/exercises_page.dart';
import 'package:fit_app/app.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/plans/find_page.dart';
import 'package:fit_app/plans/plans.dart' show planMinutes;
import 'package:fit_app/plans/plan_page.dart' show held;
import 'package:fit_app/plans/open_plan.dart';
import 'package:fit_app/plans/single_page.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/week/week.dart';
import 'package:fit_app/week/week_page.dart';
import 'package:fit_app/workout/routine_editor.dart';
import 'package:fit_app/workout/routine_page.dart';
import 'package:fit_app/you/past_workout_page.dart';
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

typedef _Data = ({Week? plan, WeekOverview? shown, List<Week> kept, Routines routines});

/// Your plan first; the rest is one tap further: finding a plan, a single workout, your own
/// workouts and the plans kept for later.
class PlansTab extends StatefulWidget {
  const PlansTab({super.key});

  @override
  State<PlansTab> createState() => _PlansTabState();
}

class _PlansTabState extends State<PlansTab> {
  Future<_Data> _load() async {
    final weeks = await store.weeks();
    final plan = weeks.where((w) => w.active).firstOrNull;
    return (
      plan: plan,
      shown: plan == null ? null : await viewOverview(today()),
      // The newest first.
      kept: weeks.reversed.where((w) => !w.active).toList(),
      routines: await loadRoutines(),
    );
  }

  Future<void> _open(Widget page) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

  /// Puts the workout [shown] at [from] where the one at [to] is, among [all] of them. Shown at
  /// once, then read again.
  Future<void> _move(List<Routine> all, List<Routine> shown, int from, int to) async {
    if (to < 0 || to >= shown.length || to == from) return;
    final moved = shown[from];
    final index = all.indexOf(shown[to]);
    setState(() {
      all.remove(moved);
      all.insert(index, moved);
    });
    await attempt(context, () => store.moveRoutine(id: moved.id, toIndex: index));
    dataChanged.value++;
  }

  Future<void> _makeOwn() async {
    final plan = await chooseOption<bool>(
      context,
      title: 'Make my own',
      options: const [
        (true, null, 'A plan', 'Put a workout on each day you train'),
        (false, null, 'A workout', 'Choose the exercises for one day'),
      ],
    );
    if (plan == null || !mounted) return;
    await _open(plan ? const WeekPage(draft: ownPlan) : const RoutineEditor());
  }

  /// Looking an exercise up is the second thing people do here.
  Widget _exercises() => QuietAction('Exercises', () => _open(const ExercisesPage()), glyph: Glyphs.search);

  @override
  Widget build(BuildContext context) => Loader(
    load: _load,
    header: PageTitle('Plans', action: _exercises()),
    builder: (context, data) {
      // A workout that only a plan kept for later has is reached by opening that plan.
      final used = {...?data.plan?.days}, kept = {for (final week in data.kept) ...week.days};
      final all = data.routines.list;
      final routines = [
        for (final r in all)
          if (used.contains(r.id) || !kept.contains(r.id)) r,
      ];
      return CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: PageTitle('Plans', action: _exercises())),
          SliverToBoxAdapter(child: data.plan == null ? _none() : _week(data)),
          SliverToBoxAdapter(child: SectionTitle(data.plan == null ? 'Other ways' : 'Another plan')),
          SliverList.list(
            children: [
              if (data.plan != null)
                ValueRow(
                  'Find a plan',
                  under: 'Ready ones, for the gym or home',
                  onTap: () => _open(const FindPage()),
                  forward: true,
                ),
              ValueRow('Make my own', under: 'Choose days and exercises', onTap: _makeOwn, forward: true),
              ValueRow(
                'Open a plan file',
                under: 'One that somebody sent you',
                onTap: () => openPlanFile(context),
                forward: true,
              ),
              const SectionTitle('Only today'),
              ValueRow(
                'A single workout',
                under: 'From 20 to 60 min',
                onTap: () => _open(const SinglePage()),
                forward: true,
              ),
            ],
          ),
          if (routines.isNotEmpty) const SliverToBoxAdapter(child: SectionTitle('Your workouts')),
          // Holding one moves it; a screen reader gets "Move up" and "Move down".
          SliverReorderableList(
            itemCount: routines.length,
            onReorderItem: (from, to) => _move(all, routines, from, to),
            proxyDecorator: (child, _, _) => Material(child: child),
            itemBuilder: (context, i) => ReorderableDelayedDragStartListener(
              key: ValueKey(routines[i].id),
              index: i,
              // One node, so the actions are read with the name of the workout.
              child: MergeSemantics(
                child: Semantics(
                  customSemanticsActions: {
                    if (i > 0) const CustomSemanticsAction(label: 'Move up'): () => _move(all, routines, i, i - 1),
                    if (i < routines.length - 1)
                      const CustomSemanticsAction(label: 'Move down'): () => _move(all, routines, i, i + 1),
                  },
                  child: ValueRow(
                    routines[i].name,
                    under: _holds(routines[i], data.routines.exercises),
                    onTap: () => _open(RoutinePage(routines[i].id)),
                    forward: true,
                  ),
                ),
              ),
            ),
          ),
          if (data.kept.isNotEmpty) const SliverToBoxAdapter(child: SectionTitle('Saved for later')),
          SliverList.builder(
            itemCount: data.kept.length,
            itemBuilder: (context, i) => ValueRow(
              data.kept[i].name,
              under: daysOf(data.kept[i].days) ?? 'No workout on any day',
              onTap: () => _open(WeekPage(id: data.kept[i].id)),
              forward: true,
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      );
    },
  );

  /// "7 exercises, 55 min".
  String _holds(Routine routine, Map<String, Exercise> exercises) => routine.exercises.isEmpty
      ? 'No exercises'
      : '${plural(mainPart(routine).length, 'exercise')}, ${routineMinutes(routine, exercises)} min';

  /// Without a plan the page says what one is for and offers one.
  Widget _none() => Padding(
    padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        Semantics(header: true, child: Text('No plan yet', style: AppType.part)),
        Text('A plan tells you what to do on each day.', style: AppType.say),
        BigButton('Find a plan', () => _open(const FindPage())),
      ],
    ),
  );

  /// The week of the plan in use, all seven days. A day done opens what was done; any other, its
  /// choices.
  Widget _week(_Data data) {
    final plan = data.plan!, shown = data.shown!;
    void day(int i) => _open(switch (shown.days[i].doneWorkout) {
      final done? => PastWorkoutPage(id: done),
      null => WeekPage(id: plan.id, day: i),
    });
    final workouts = [for (final id in plan.days) ?data.routines.byId[id]];
    final minutes = planMinutes(workouts, data.routines.exercises);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(header: true, child: Text(held(plan.name), style: AppType.part)),
              if (minutes > 0)
                Text(held('About $minutes min a day'), style: AppType.small.copyWith(color: context.colors.dim)),
            ],
          ),
        ),
        for (var i = 0; i < 7; i++)
          planDay(context, week: plan, day: i, routines: data.routines, shown: shown, meet: true, onTap: () => day(i)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Align(
            alignment: Alignment.centerLeft,
            child: QuietAction('Change the days', () => _open(WeekPage(id: plan.id))),
          ),
        ),
      ],
    );
  }
}
