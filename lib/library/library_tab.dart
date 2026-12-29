import 'package:fit_app/library/exercise_browser.dart';
import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/library/new_exercise.dart';
import 'package:fit_app/plans/plans_browser.dart';
import 'package:fit_app/plans/share_page.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// The exercises and the plans.
class LibraryTab extends StatefulWidget {
  const LibraryTab({super.key});

  @override
  State<LibraryTab> createState() => _LibraryTabState();
}

class _LibraryTabState extends State<LibraryTab> {
  var _plans = false;

  /// Keep the Plans tab alive after the first visit.
  var _seenPlans = false;

  void _open(Widget page) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Scaffold removes the keyboard inset from its body's MediaQuery.
        if (_plans || !isBigText(context) || size.maxHeight >= 600 || View.of(context).viewInsets.bottom == 0) ...[
          TopBar(
            left: Text('Library', style: Theme.of(context).textTheme.headlineSmall),
            right: _plans
                ? TextAction('Share yours', () => _open(const SharePage()), end: true)
                : TextAction('New', () => _open(const NewExercisePage()), end: true),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Wrap(
              spacing: 24,
              children: [
                _part('Exercises', chosen: !_plans, onTap: () => setState(() => _plans = false)),
                _part('Plans', chosen: _plans, onTap: () => setState(() => _plans = _seenPlans = true)),
              ],
            ),
          ),
        ],
        Expanded(
          // Both stay, so a search and a filter are kept. Nothing on the hidden one should keep moving.
          child: IndexedStack(
            index: _plans ? 1 : 0,
            sizing: StackFit.expand,
            children: [
              TickerMode(
                enabled: !_plans && TickerMode.valuesOf(context).enabled,
                child: ExerciseBrowser(onTap: (e) => openExercise(context, e.id)),
              ),
              if (_seenPlans)
                TickerMode(enabled: _plans && TickerMode.valuesOf(context).enabled, child: const PlansBrowser())
              else
                const SizedBox(),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _part(String name, {required bool chosen, required VoidCallback onTap}) {
    final style = Theme.of(context).textTheme.titleMedium!;
    return Semantics(
      button: true,
      selected: chosen,
      inMutuallyExclusiveGroup: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Text(
              name,
              style: chosen ? style.copyWith(fontWeight: FontWeight.w700) : style.copyWith(color: context.colors.dim),
            ),
          ),
        ),
      ),
    );
  }
}
