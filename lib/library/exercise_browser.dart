import 'package:fit_app/library/parts.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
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
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
          child: TextField(
            textInputAction: TextInputAction.search,
            onChanged: (text) => setState(() => _search = text),
            decoration: fieldDecoration(context, hint: 'Search ${_total ?? ''} exercises'.replaceAll('  ', ' ')),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          child: Row(children: [for (final group in _groups) _filter(group)]),
        ),
        Divider(color: c.line),
        Expanded(
          child: Loader(
            of: (_search, _group),
            load: _load,
            builder: (context, found) => found.isEmpty
                ? const SingleChildScrollView(
                    padding: EdgeInsets.all(20),
                    child: Text('Nothing found. Try another name, or create your own exercise.'),
                  )
                : _grid(context, found),
          ),
        ),
      ],
    );
  }

  Widget _filter(String group) {
    final c = context.colors;
    final selected = group == _group;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: () => setState(() => _group = group),
        child: Container(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 11),
          child: IntrinsicWidth(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const SizedBox(height: 8),
                Text(
                  group,
                  style: selected ? const TextStyle(fontWeight: FontWeight.w700) : TextStyle(color: c.dim),
                ),
                const SizedBox(height: 5),
                Container(height: 3, color: selected ? c.ink : Colors.transparent),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _grid(BuildContext context, List<Exercise> found) {
    final columns = largeText(context) ? 1 : 2;
    final scaler = MediaQuery.textScalerOf(context);
    final text = Theme.of(context).textTheme;
    double line(TextStyle style) => scaler.scale(style.fontSize!) * style.height!;
    // Room for the picture, two lines of name and the muscle.
    final height = 140 + line(text.titleSmall!) * 2 + line(text.bodySmall!);
    return GridView.builder(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: columns, mainAxisExtent: height),
      itemCount: found.length,
      itemBuilder: (context, i) => _cell(context, found[i], rightLine: columns == 2 && i.isEven),
    );
  }

  Widget _cell(BuildContext context, Exercise e, {required bool rightLine}) {
    final c = context.colors;
    final selected = widget.chosen.contains(e.id);
    final line = BorderSide(color: c.line);
    return Semantics(
      key: ValueKey(e.id),
      button: true,
      selected: selected,
      child: InkWell(
        onTap: () => widget.onTap(e),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: selected ? c.up : null,
            border: Border(bottom: line, right: rightLine ? line : BorderSide.none),
          ),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(border: selected ? Border.all(color: c.ink, width: 2) : null),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: Center(child: ExerciseImage(pictureId(e)))),
                  const SizedBox(height: 4),
                  Text(
                    e.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  Text(
                    mainMuscle(e),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall!.copyWith(color: c.dim),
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
