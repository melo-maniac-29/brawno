import 'package:fit_app/library/wording.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/ui/shapes.dart';
import 'package:material_ui/material_ui.dart';

const _groups = ['All', 'Chest', 'Back', 'Legs', 'Shoulders', 'Arms', 'Core'];

/// Search, muscle filter and a grid of all matching exercises.
class ExerciseBrowser extends StatefulWidget {
  const ExerciseBrowser({super.key, required this.onTap, this.chosen = const []});
  final ValueChanged<Exercise> onTap;

  /// Ids drawn as selected.
  final List<String> chosen;

  @override
  State<ExerciseBrowser> createState() => _ExerciseBrowserState();
}

class _ExerciseBrowserState extends State<ExerciseBrowser> {
  var _search = '';
  var _group = 'All';
  int? _total;

  Future<List<Exercise>> _load() async {
    final found = await store.exercises(search: _search, group: _group == 'All' ? null : _group);
    final all = _search.isEmpty && _group == 'All' ? found : await store.exercises(search: '');
    if (mounted && all.length != _total) setState(() => _total = all.length);
    return found;
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: TextField(
          textInputAction: TextInputAction.search,
          onChanged: (text) => setState(() => _search = text),
          decoration: InputDecoration(hintText: 'Search ${_total ?? ''} exercises'.replaceAll('  ', ' ')),
        ),
      ),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(children: [for (final group in _groups) _filter(group)]),
      ),
      Expanded(
        child: Loader(
          of: (_search, _group),
          load: _load,
          builder: (context, found) => found.isEmpty
              ? const SingleChildScrollView(child: Say('Nothing found. Try another name, or create your own exercise.'))
              : _grid(context, found),
        ),
      ),
    ],
  );

  Widget _filter(String group) {
    final c = context.colors;
    final style = Theme.of(context).textTheme.bodyMedium!;
    final selected = group == _group;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: () => setState(() => _group = group),
        child: Container(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          // As wide as its word, so the underline is too.
          child: IntrinsicWidth(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 12),
                Text(
                  group,
                  textAlign: TextAlign.center,
                  style: selected ? style.copyWith(fontWeight: FontWeight.w700) : style.copyWith(color: c.dim),
                ),
                const SizedBox(height: 4),
                Container(
                  height: 4,
                  decoration: ShapeDecoration(
                    color: selected ? c.hot : Colors.transparent,
                    shape: const SlantBorder(radius: 0, lean: 0.56),
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _grid(BuildContext context, List<Exercise> found) {
    final columns = isBigText(context) ? 1 : 2;
    final scaler = MediaQuery.textScalerOf(context);
    final text = Theme.of(context).textTheme;
    double line(TextStyle style) => scaler.scale(style.fontSize!) * style.height!;
    // Room for the picture, two lines of name and the muscle.
    final height = 184 + line(text.titleSmall!) * 2 + line(text.bodySmall!);
    return GridView.builder(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        mainAxisExtent: height,
        mainAxisSpacing: 2,
        crossAxisSpacing: 2,
      ),
      itemCount: found.length,
      itemBuilder: (context, i) => _tile(context, found[i], atEdge: i % columns == 0),
    );
  }

  /// A flat tile. Those [atEdge] of the screen keep the page margin.
  Widget _tile(BuildContext context, Exercise e, {required bool atEdge}) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final selected = widget.chosen.contains(e.id);
    return Semantics(
      key: ValueKey(e.id),
      button: true,
      selected: selected,
      child: InkWell(
        onTap: () => widget.onTap(e),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(border: selected ? Border.all(color: c.ink, width: 2) : null),
          child: ColoredBox(
            color: c.up,
            child: Padding(
              padding: EdgeInsets.fromLTRB(atEdge ? 24 : 16, 16, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: Center(child: ExerciseImage(pictureId(e)))),
                  const SizedBox(height: 8),
                  Text(e.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: text.titleSmall),
                  Text(
                    mainMuscle(e),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodySmall!.copyWith(color: c.dim),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
