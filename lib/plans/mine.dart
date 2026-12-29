import 'package:fit_app/app.dart';
import 'package:fit_app/plans/open_plan.dart';
import 'package:fit_app/plans/wording.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/rows.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/week/week.dart';
import 'package:fit_app/week/week_page.dart';
import 'package:fit_app/workout/routine_editor.dart';
import 'package:fit_app/workout/routine_row.dart';
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

typedef _Data = ({List<Week> weeks, Routines routines});

/// The person's own weeks and routines.
class Mine extends StatefulWidget {
  const Mine({super.key});

  @override
  State<Mine> createState() => _MineState();
}

class _MineState extends State<Mine> {
  Future<_Data> _load() async => (weeks: await store.weeks(), routines: await loadRoutines());

  Future<void> _open(Widget page) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

  /// Puts the routine at [from] where [to] is. Shown at once, then read again.
  Future<void> _move(List<Routine> routines, int from, int to) async {
    if (to < 0 || to >= routines.length || to == from) return;
    final moved = routines[from];
    setState(() => routines.insert(to, routines.removeAt(from)));
    await attempt(context, () => store.moveRoutine(id: moved.id, toIndex: to));
    dataChanged.value++;
  }

  @override
  Widget build(BuildContext context) => Loader(
    load: _load,
    builder: (context, data) {
      final weeks = data.weeks.reversed.toList()..sort((a, b) => (b.active ? 1 : 0) - (a.active ? 1 : 0));
      final routines = data.routines.list;
      return CustomScrollView(
        slivers: [
          const SliverToBoxAdapter(child: SectionTitle('My weeks')),
          if (weeks.isEmpty)
            const SliverToBoxAdapter(child: _Line('No week yet. Pick one under Whole week, or make your own.')),
          SliverList.builder(itemCount: weeks.length, itemBuilder: (context, i) => _week(weeks[i])),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 12, 8),
              child: SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 16,
                  children: [
                    Semantics(
                      header: true,
                      child: const Text('My routines', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                    SideButton(
                      'New',
                      () => _open(const RoutineEditor()),
                      semanticLabel: 'New routine',
                      leading: Icons.add,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (routines.isEmpty) const SliverToBoxAdapter(child: _Line('No routines yet.')),
          // Long-press to drag; a screen reader gets "Move up" and "Move down".
          SliverReorderableList(
            itemCount: routines.length,
            onReorderItem: (from, to) => _move(routines, from, to),
            proxyDecorator: (child, _, _) => Material(child: child),
            itemBuilder: (context, i) => ReorderableDelayedDragStartListener(
              key: ValueKey(routines[i].id),
              index: i,
              child: Semantics(
                customSemanticsActions: {
                  if (i > 0) const CustomSemanticsAction(label: 'Move up'): () => _move(routines, i, i - 1),
                  if (i < routines.length - 1)
                    const CustomSemanticsAction(label: 'Move down'): () => _move(routines, i, i + 1),
                },
                child: RoutineRow(routines[i], exercises: data.routines.exercises),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextAction('Open a plan file', () => openPlanFile(context), icon: Icons.file_open_outlined),
              ),
            ),
          ),
        ],
      );
    },
  );

  Widget _week(Week week) {
    final days = week.days.nonNulls.length;
    return DayRow(
      name: week.name,
      under: [if (week.active) 'In use', daysAWeek(days)].join(', '),
      trailing: Icons.chevron_right,
      onTap: () => _open(WeekPage(id: week.id)),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.fromLTRB(24, 0, 24, 8), child: Text(text));
}
