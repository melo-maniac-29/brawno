import 'package:fit_app/library/exercise_browser.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:material_ui/material_ui.dart';

/// Lets the user choose exercises, in order. Empty when they go back.
/// With [single], tapping one chooses it at once.
Future<List<String>> pickExercises(BuildContext context, {bool single = false}) async {
  // In the colours of the page it opens from: black during a workout.
  final page = inRoomOf(context, _Picker(single: single));
  return await Navigator.push<List<String>>(context, MaterialPageRoute(builder: (_) => page)) ?? const [];
}

class _Picker extends StatefulWidget {
  const _Picker({required this.single});
  final bool single;

  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  final _chosen = <String>[];

  @override
  Widget build(BuildContext context) {
    final title = Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
      child: Headline(
        widget.single ? 'Choose an exercise' : 'Add exercises',
        AppType.question.copyWith(fontSize: 40),
        header: true,
      ),
    );
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: widget.single
                  ? ExerciseBrowser(top: const PageHead(), title: title, onTap: (e) => Navigator.pop(context, [e.id]))
                  : ExerciseBrowser.multi(
                      top: const PageHead(),
                      title: title,
                      chosen: _chosen,
                      onTap: (e) => setState(() => _chosen.remove(e.id) ? null : _chosen.add(e.id)),
                    ),
            ),
            if (_chosen.isNotEmpty)
              Padding(
                // With the keyboard up every line counts.
                padding: EdgeInsets.fromLTRB(24, 8, 24, MediaQuery.viewInsetsOf(context).bottom > 0 ? 8 : 16),
                child: BigButton('Add ${plural(_chosen.length, 'exercise')}', () => Navigator.pop(context, _chosen)),
              ),
          ],
        ),
      ),
    );
  }
}
