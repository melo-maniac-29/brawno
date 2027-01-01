import 'dart:convert';

import 'package:fit_app/app.dart';
import 'package:fit_app/library/new_exercise.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// What the exercise lists and the workouts can be narrowed to.
const muscleGroups = ['Chest', 'Back', 'Legs', 'Shoulders', 'Arms', 'Core'];

/// A part of the body as a person says it.
String groupName(String group) => group == 'Core' ? 'Belly' : group;

/// Every exercise, those done lately with the last weight of each, what there is to filter by
/// equipment, and the most common.
typedef _Catalogue = (List<Exercise>, List<String>, List<String>, Set<Object?>, Map<String, int>);

/// Search and filter the same list in the library and picker. While searching, the field moves to
/// the top: what stands above it goes, and a way back comes before it.
class ExerciseBrowser extends StatefulWidget {
  const ExerciseBrowser({super.key, required this.onTap, this.top, this.title}) : chosen = null;

  /// Several can be chosen, and each is marked.
  const ExerciseBrowser.multi({
    super.key,
    required this.onTap,
    required List<String> this.chosen,
    this.top,
    this.title,
  });

  final ValueChanged<Exercise> onTap;

  /// Ids drawn as chosen, or null where one tap is the answer.
  final List<String>? chosen;

  /// The way back of a page over another, and its title. Both go while searching.
  final Widget? top, title;

  @override
  State<ExerciseBrowser> createState() => _ExerciseBrowserState();
}

class _ExerciseBrowserState extends State<ExerciseBrowser> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  var _searching = false;
  String? _group, _equipment;

  String get _search => _text.text.trim();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (_focus.hasFocus) _setSearching(true);
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  void _setSearching(bool searching) {
    if (searching == _searching) return;
    setState(() => _searching = searching);
  }

  void _leaveSearch() {
    _text.clear();
    _focus.unfocus();
    _setSearching(false);
    setState(() {});
  }

  Future<_Catalogue> _load() async {
    final all = await store.exercises(search: '');
    final recent = await store.recentExerciseIds(limit: all.length);
    final common = jsonDecode(await rootBundle.loadString('assets/common.json', cache: false)) as List;
    final weights = <String, int>{};
    for (final id in recent.take(3)) {
      if ((await store.lastWorkingSet(exerciseId: id))?.weightGrams case final grams? when grams > 0) {
        weights[id] = grams;
      }
    }
    return (all, recent, _equipmentIn(all), common.toSet(), weights);
  }

  /// No equipment, then what most exercises use, and Other last.
  List<String> _equipmentIn(List<Exercise> all) {
    final uses = <String, int>{};
    for (final label in all.expand((e) => e.equipment)) {
      uses[label] = (uses[label] ?? 0) + 1;
    }
    int end(String label) => switch (label) {
      'No equipment' => -1,
      'Other' => 1,
      _ => 0,
    };
    return uses.keys.toList()..sort((a, b) {
      var order = end(a).compareTo(end(b));
      if (order == 0) order = uses[b]!.compareTo(uses[a]!);
      return order != 0 ? order : a.compareTo(b);
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_searching,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _leaveSearch();
    },
    child: Loader(load: _load, builder: _body),
  );

  Widget _body(BuildContext context, _Catalogue data) {
    final big = isBigText(context);
    final title = _searching ? null : widget.title;
    final filters = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
          child: Row(
            spacing: 16,
            children: [
              for (final group in [null, ...muscleGroups])
                _Part(group == null ? 'All' : groupName(group), chosen: _group == group, () {
                  FocusScope.of(context).unfocus();
                  setState(() => _group = group);
                }),
            ],
          ),
        ),
        _equipmentLine(context, data.$3),
      ],
    );
    // With large words or the keyboard up these scroll with the list, or nothing of it would be left to see.
    final inList = big || _searching;
    // With large words a typed one brings the results first, unless there is a filter to take off.
    final resultsFirst = big && _search.isNotEmpty && _group == null && _equipment == null;
    final above = <Widget>[if (inList && !resultsFirst) filters];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // With Reduce motion it is there at once. AnimatedSize cannot take no time at all.
        if (MediaQuery.disableAnimationsOf(context))
          _above(title)
        else
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            alignment: Alignment.topCenter,
            child: _above(title),
          ),
        _field(context, data.$1.length),
        if (!inList) filters,
        Expanded(
          child: _search.isEmpty && _group == null
              ? _list(context, data.$1, data, above)
              : Loader(
                  part: true,
                  of: (_search, _group),
                  load: () => store.exercises(search: _search, group: _group),
                  builder: (context, found) => _list(context, found, data, above),
                ),
        ),
      ],
    );
  }

  /// The equipment most have, a pill each; the others are one more tap away.
  static const _usual = ['Machine', 'Dumbbells', 'Barbell', 'No equipment'];

  Widget _equipmentLine(BuildContext context, List<String> all) {
    void take(String? equipment) {
      FocusScope.of(context).unfocus();
      setState(() => _equipment = equipment);
    }

    final others = [
      for (final e in all)
        if (!_usual.contains(e)) e,
    ];
    final other = others.contains(_equipment) ? _equipment : null;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
      child: Row(
        spacing: 8,
        children: [
          for (final label in _usual)
            if (all.contains(label))
              PillButton(label, () => take(_equipment == label ? null : label), chosen: _equipment == label),
          if (others.isNotEmpty)
            PillButton(
              other ?? 'More',
              () async {
                FocusScope.of(context).unfocus();
                final value = await choose(context, 'Equipment', [
                  ('Any', ''),
                  for (final option in others) (option, option),
                ], current: _equipment ?? '');
                if (value != null && mounted) take(value.isEmpty ? null : value);
              },
              chosen: other != null,
              trailing: Glyphs.down,
              semanticLabel: 'More equipment${other == null ? '' : ', $other'}',
            ),
        ],
      ),
    );
  }

  Widget _above(Widget? title) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [if (!_searching) ?widget.top, ?title]);

  Widget _field(BuildContext context, int count) {
    final c = context.colors;
    const shape = OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14)), borderSide: BorderSide.none);
    return Padding(
      padding: EdgeInsets.fromLTRB(_searching ? 8 : 24, _searching ? 8 : 0, 24, 0),
      child: Row(
        children: [
          if (_searching)
            IconButton(
              tooltip: 'Back',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              icon: Glyph(Glyphs.back, color: c.ink),
              onPressed: _leaveSearch,
            ),
          Expanded(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: TextField(
                controller: _text,
                focusNode: _focus,
                textInputAction: TextInputAction.search,
                style: AppType.text,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                  prefixIcon: _searching ? null : Center(widthFactor: 1, child: Glyph(Glyphs.search, color: c.dim)),
                  suffixIcon: _text.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear the search',
                          icon: const Glyph(Glyphs.close),
                          onPressed: () => setState(_text.clear),
                        ),
                  // Large words leave no room for the count.
                  hintText: isBigText(context) ? 'Search' : 'Search $count exercises',
                  hintStyle: AppType.text.copyWith(color: c.dim),
                  border: shape,
                  enabledBorder: shape,
                  focusedBorder: shape,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _list(BuildContext context, List<Exercise> found, _Catalogue data, List<Widget> above) {
    final (_, recent, _, common, weights) = data;
    final matches = {
      for (final e in found)
        if (_equipment == null || e.equipment.contains(_equipment)) e.id: e,
    };
    final filtered = _group != null || _equipment != null;
    final again = Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: QuietAction('Show all again', () => setState(() => _group = _equipment = null)),
      ),
    );
    final items = <Object>[...above];
    if (matches.isEmpty) {
      items.add(_Nothing(_search, again: filtered ? again : null));
    } else {
      if (filtered) items.add(again);
      if (_search.isNotEmpty) {
        items.addAll(matches.values);
      } else {
        // With a filter the order stays, and the headings go.
        final latest = recent.where(matches.containsKey).take(3).toList();
        if (latest.isNotEmpty) {
          if (!filtered) items.add('You did these lately');
          for (final id in latest) {
            items.add(matches.remove(id)!);
          }
        }
        // Each part keeps the order of the core: most done, then best known, then by name.
        for (final (heading, known) in [('Most common', true), ('Other exercises', false)]) {
          final part = matches.values.where((e) => common.contains(e.id) == known);
          if (part.isNotEmpty) {
            if (!filtered) items.add(heading);
            items.addAll(part);
          }
        }
      }
    }
    return ListView.builder(
      // The list without a search keeps its place while one searches.
      key: _search.isEmpty
          ? PageStorageKey<String>('exercises $_group $_equipment')
          : ValueKey((_search, _group, _equipment)),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.only(top: 8, bottom: 16),
      itemCount: items.length,
      // Rows read the theme through this page, not through the list: a change of theme while the
      // list is open would leave rows that asked the list itself in the old colours.
      itemBuilder: (_, i) => switch (items[i]) {
        final String heading => SectionTitle(heading),
        final Exercise e => _row(context, e, weights[e.id]),
        final other => other as Widget,
      },
    );
  }

  Widget _row(BuildContext context, Exercise e, int? grams) {
    final chosen = widget.chosen?.contains(e.id);
    final pounds = settings.value.pounds;
    // With a part of the body chosen, saying it on every row tells nothing.
    final under = [if (_group == null) groupName(muscleGroup(mainMuscle(e))), ...e.equipment].join(', ');
    final row = ValueRow(
      e.name,
      under: e.custom ? 'Your own' : capitalised(under.toLowerCase()),
      value: chosen != null
          ? (chosen ? 'Chosen' : null)
          : grams == null
          ? null
          : '${formatWeight(grams, pounds: pounds)}\u00a0${weightUnit(pounds: pounds)}',
      onTap: () => widget.onTap(e),
    );
    return chosen == null
        ? KeyedSubtree(key: ValueKey(e.id), child: row)
        : Semantics(key: ValueKey(e.id), selected: chosen, child: row);
  }
}

/// A part of the body to narrow to: a word, the chosen one in ink over a line.
class _Part extends StatelessWidget {
  const _Part(this.name, this.onTap, {required this.chosen});
  final String name;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      selected: chosen,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: chosen ? c.ink : Colors.transparent, width: 2)),
              ),
              child: Text(name, style: AppType.weight(chosen ? 700 : 400, 15).copyWith(color: chosen ? c.ink : c.dim)),
            ),
          ),
        ),
      ),
    );
  }
}

/// Nothing found, and the likely ways on.
class _Nothing extends StatelessWidget {
  const _Nothing(this.search, {this.again});
  final String search;
  final Widget? again;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Headline(
            search.isEmpty ? 'Nothing like that' : 'Nothing called “$search”',
            AppType.question.copyWith(fontSize: 40),
            header: true,
          ),
        ),
        if (search.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text('Try another word, or make it yourself.', style: AppType.text),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: BigButton(
              'Make “$search”',
              () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => NewExercisePage(name: search))),
              kind: BigKind.second,
            ),
          ),
        ],
        ?again,
      ],
    ),
  );
}
