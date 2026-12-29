import 'package:fit_app/library/wording.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

const _groups = ['All', 'Chest', 'Back', 'Legs', 'Shoulders', 'Arms', 'Core'];

/// Count programmed appearances, excluding optional swaps.
Future<Map<String, int>> _frequency() async {
  final source = plans is ShippedPlans ? plans : ShippedPlans();
  final counts = <String, int>{};
  String? after;
  do {
    final page = await source.find((place: null, days: null), after: after);
    for (final card in page.plans) {
      for (final routine in (await card.open()).routines) {
        for (final e in routine.exercises) {
          counts[e.exerciseId] = (counts[e.exerciseId] ?? 0) + 1;
        }
      }
    }
    after = page.next;
  } while (after != null);
  return counts;
}

Map<String, int>? _common;

/// Search and filter the same list in the library and picker.
class ExerciseBrowser extends StatefulWidget {
  const ExerciseBrowser({super.key, required this.onTap, this.chosen = const []}) : _showChecks = false;

  /// Show checkboxes even before the first selection.
  const ExerciseBrowser.multi({super.key, required this.onTap, required this.chosen}) : _showChecks = true;

  final ValueChanged<Exercise> onTap;
  final bool _showChecks;

  /// Ids drawn as selected.
  final List<String> chosen;

  @override
  State<ExerciseBrowser> createState() => _ExerciseBrowserState();
}

class _ExerciseBrowserState extends State<ExerciseBrowser> {
  var _search = '';
  var _group = 'All';
  var _equipment = 'All';

  Future<(List<Exercise>, List<String>, List<String>)> _load() async {
    final all = await store.exercises(search: '');
    final recent = await store.recentExerciseIds(limit: all.length);
    _common ??= await _frequency();
    final labels = all.expand((e) => e.equipment).toSet().toList()..sort();
    return (all, recent, ['All', ...labels]);
  }

  @override
  Widget build(BuildContext context) => Loader(
    load: _load,
    builder: (context, data) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: TextField(
            textInputAction: TextInputAction.search,
            onChanged: (text) => setState(() => _search = text.trim()),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: 'Search ${data.$1.length} exercises',
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Wrap(
            spacing: 16,
            children: [
              _filter('Muscle', _group, _groups, (value) => _group = value),
              _filter('Equipment', _equipment, data.$3, (value) => _equipment = value),
            ],
          ),
        ),
        Expanded(
          child: _search.isEmpty && _group == 'All'
              ? _list(data.$1, data.$2)
              : Loader(
                  of: (_search, _group),
                  load: () => store.exercises(search: _search, group: _group == 'All' ? null : _group),
                  builder: (context, found) => _list(found, data.$2),
                ),
        ),
      ],
    ),
  );

  Widget _filter(String title, String current, List<String> choices, ValueChanged<String> update) => Semantics(
    button: true,
    label: current == 'All' ? null : title,
    child: InkWell(
      onTap: () async {
        FocusScope.of(context).unfocus();
        final value = await choose(context, title, [for (final label in choices) (label, label)], current: current);
        if (mounted && value != null) setState(() => update(value));
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(child: Text(current == 'All' ? title : current)),
            const Icon(Icons.expand_more),
          ],
        ),
      ),
    ),
  );

  Widget _list(List<Exercise> found, List<String> recent) {
    final matches = {
      for (final e in found)
        if (_equipment == 'All' || e.equipment.contains(_equipment)) e.id: e,
    };
    if (matches.isEmpty) {
      return ListView(
        children: [
          const Say('Nothing found. Try another name, or create your own exercise.'),
          if (_group != 'All' || _equipment != 'All')
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: TextAction('Clear filters', () => setState(() => _group = _equipment = 'All')),
            ),
        ],
      );
    }
    final items = <Object>[];
    if (_search.isNotEmpty) {
      items.addAll(matches.values);
    } else {
      final latest = recent.where(matches.containsKey).take(3).toList();
      if (latest.isNotEmpty) {
        items.add('You did these lately');
        for (final id in latest) {
          items.add(matches.remove(id)!);
        }
      }
      final counts = _common!;
      final sorted = matches.values.toList()
        ..sort((a, b) {
          final rank = (counts[b.id] ?? 0).compareTo(counts[a.id] ?? 0);
          return rank != 0 ? rank : a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
      String? section;
      for (final e in sorted) {
        final heading = counts.containsKey(e.id) ? 'Most common' : 'Other exercises';
        if (heading != section) items.add(section = heading);
        items.add(e);
      }
    }
    return ListView.builder(
      key: ValueKey((_search, _group, _equipment)),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: items.length,
      itemBuilder: (context, i) {
        final item = items[i];
        return item is String ? SectionTitle(item) : _row(context, item as Exercise);
      },
    );
  }

  Widget _row(BuildContext context, Exercise e) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final selected = widget.chosen.contains(e.id);
    final picking = widget._showChecks || widget.chosen.isNotEmpty;
    return Ruled(
      key: ValueKey(e.id),
      selected: picking ? selected : null,
      onTap: () => widget.onTap(e),
      child: Row(
        spacing: 16,
        children: [
          SizedBox.square(dimension: 56, child: ExerciseImage(pictureId(e))),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(e.name, style: text.titleSmall),
                Text(
                  [mainMuscle(e), ...e.equipment.map((s) => s.toLowerCase())].where((s) => s.isNotEmpty).join(', '),
                  style: text.bodySmall!.copyWith(color: c.dim),
                ),
              ],
            ),
          ),
          Icon(
            picking ? (selected ? Icons.check_box : Icons.check_box_outline_blank) : Icons.chevron_right,
            color: selected ? c.ink : c.dim,
          ),
        ],
      ),
    );
  }
}
