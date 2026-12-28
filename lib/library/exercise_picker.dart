import 'package:fit_app/library/exercise_browser.dart';
import 'package:fit_app/library/parts.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// Lets the user choose exercises, in order. Empty when they go back.
/// With [single], tapping one chooses it at once.
Future<List<String>> pickExercises(BuildContext context, {bool single = false}) async =>
    await Navigator.push<List<String>>(context, MaterialPageRoute(builder: (_) => _Picker(single: single))) ?? const [];

class _Picker extends StatefulWidget {
  const _Picker({required this.single});
  final bool single;

  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  final _chosen = <String>[];

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        children: [
          TopBar(
            left: Text(
              widget.single ? 'Choose an exercise' : 'Add exercises',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            right: TextAction('Cancel', () => Navigator.pop(context)),
          ),
          Expanded(
            child: ExerciseBrowser(
              chosen: _chosen,
              onTap: (e) {
                if (widget.single) return Navigator.pop(context, [e.id]);
                setState(() => _chosen.remove(e.id) ? null : _chosen.add(e.id));
              },
            ),
          ),
          if (_chosen.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: MainButton('Add ${plural(_chosen.length, 'exercise')}', () => Navigator.pop(context, _chosen)),
            ),
        ],
      ),
    ),
  );
}
