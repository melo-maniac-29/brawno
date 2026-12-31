import 'package:fit_app/app.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/plans/find_page.dart';
import 'package:fit_app/plans/open_plan.dart';
import 'package:fit_app/plans/single_page.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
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
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

typedef _Data = ({Week? plan, List<Week> kept, Routines routines});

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
    return (
      plan: weeks.where((w) => w.active).firstOrNull,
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
        (true, null, 'A plan', 'Workouts for the days of a week'),
        (false, null, 'A workout', 'Exercises for one day'),
      ],
    );
    if (plan == null || !mounted) return;
    await _open(plan ? const WeekPage(draft: ownPlan) : const RoutineEditor());
  }

  @override
  Widget build(BuildContext context) => Loader(
    load: _load,
    header: const PageTitle('Plans'),
    builder: (context, data) {
      // A workout that only a plan kept for later has is reached by opening that plan.
      final used = {...?data.plan?.days}, kept = {for (final week in data.kept) ...week.days};
      final all = data.routines.list;
      final routines = [
        for (final r in all)
          if (used.contains(r.id) || !kept.contains(r.id)) r,
      ];
      final dim = context.colors.dim;
      return CustomScrollView(
        slivers: [
          const SliverToBoxAdapter(child: PageTitle('Plans')),
          SliverToBoxAdapter(
            child: data.plan == null
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                    child: Text('You have no plan yet.', style: AppType.text.copyWith(fontSize: 20)),
                  )
                : _yours(data.plan!),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 18),
              child: Column(
                children: [
                  ValueRow(
                    data.plan == null ? 'Find a plan' : 'Find another plan',
                    under: 'For the gym or at home, 2 to 6 days',
                    onTap: () => _open(const FindPage()),
                    forward: true,
                  ),
                  ValueRow(
                    'Do a single workout',
                    under: 'From 20 to 60 min',
                    onTap: () => _open(const SinglePage()),
                    forward: true,
                  ),
                ],
              ),
            ),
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
          if (data.kept.isNotEmpty) const SliverToBoxAdapter(child: SectionTitle('Kept for later')),
          SliverList.builder(
            itemCount: data.kept.length,
            itemBuilder: (context, i) => ValueRow(
              data.kept[i].name,
              under: daysOf(data.kept[i].days) ?? 'No workout on any day',
              onTap: () => _open(WeekPage(id: data.kept[i].id)),
              forward: true,
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
              child: DefaultTextStyle.merge(
                style: TextStyle(color: dim),
                child: Wrap(
                  spacing: 32,
                  children: [
                    QuietAction('Make my own', _makeOwn),
                    QuietAction('Open a plan file', () => openPlanFile(context)),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    },
  );

  /// "7 exercises, 55 min".
  String _holds(Routine routine, Map<String, Exercise> exercises) => routine.exercises.isEmpty
      ? 'No exercises'
      : '${plural(mainPart(routine).length, 'exercise')}, ${routineMinutes(routine, exercises)} min';

  /// The plan in use: all of it is one button to its page.
  Widget _yours(Week plan) {
    final days = daysOf(plan.days);
    return Semantics(
      container: true,
      button: true,
      label: [
        'Your plan',
        plan.name,
        for (var i = 0; i < 7; i++)
          if (plan.days[i] != null) weekdayNames[i],
      ].join(', '),
      onTap: () => _open(WeekPage(id: plan.id)),
      excludeSemantics: true,
      child: InkWell(
        onTap: () => _open(WeekPage(id: plan.id)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Your plan', style: AppType.text.copyWith(color: context.colors.dim)),
              Headline(plan.name, AppType.day.copyWith(fontSize: 36)),
              const SizedBox(height: 8),
              Text(days ?? 'No workout on any day', style: AppType.text),
            ],
          ),
        ),
      ),
    );
  }
}
