import 'package:fit_app/app.dart';
import 'package:fit_app/first/ready_plans.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/routine_editor.dart';
import 'package:material_ui/material_ui.dart';

typedef _Data = ({List<Draft> drafts, Map<String, Exercise> exercises});

/// The routines of the chosen plan, to look through and change before they are saved.
class PlanPage extends StatefulWidget {
  const PlanPage(this.choices, {super.key});
  final SetupChoices choices;

  @override
  State<PlanPage> createState() => _PlanPageState();
}

class _PlanPageState extends State<PlanPage> {
  var _saving = false;

  /// Why the plan was not saved. Shown above the button, which tries again.
  String? _failed;

  Future<_Data> _load() async {
    final drafts = await widget.choices.plan();
    final exercises = await exercisesById([
      for (final d in drafts)
        for (final e in d.routine.exercises) e.exerciseId,
    ]);
    return (drafts: drafts, exercises: exercises);
  }

  Future<void> _use(List<Draft> drafts) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _failed = null;
    });
    final navigator = Navigator.of(context);
    try {
      await store.savePlan(
        routines: [
          for (final d in drafts)
            if (!d.leftOut) d.routine,
        ],
      );
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _failed = errorText(e);
        });
      }
      return;
    }
    // It stays busy: the page is on its way out.
    await goHome(navigator);
  }

  Future<void> _open(Draft draft) async {
    if (draft.leftOut) return setState(() => draft.leftOut = false);
    final edited = await Navigator.push<Edited>(
      context,
      MaterialPageRoute(builder: (_) => RoutineEditor(draft: draft.routine)),
    );
    if (edited == null || !mounted) return;
    setState(() {
      final routine = edited.$1;
      routine == null ? draft.leftOut = true : draft.routine = routine;
    });
  }

  @override
  Widget build(BuildContext context) {
    final back = TopBar(left: TextAction('Back', () => Navigator.maybePop(context)));
    return Scaffold(
      body: SafeArea(
        // The button of the step before was about here; a double tap must not press this one.
        child: Settle(
          child: Loader(
            header: back,
            load: _load,
            builder: (context, data) => Column(
              children: [
                back,
                Expanded(child: _routines(context, data)),
                if (_failed != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(_failed!, style: TextStyle(color: context.colors.hotText)),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                  child: MainButton(
                    'Use this plan',
                    _saving || data.drafts.every((d) => d.leftOut) ? null : () => _use(data.drafts),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _routines(BuildContext context, _Data data) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final days = widget.choices.days;
    final words = days == 1 ? 'day a week. Change it any time.' : 'days a week, in turn. Miss one and it simply waits.';
    return ListView(
      children: [
        GiantCount(days, words, says: '$days $words'),
        const SizedBox(height: 8),
        for (final draft in data.drafts)
          Ruled(
            onTap: () => _open(draft),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(draft.routine.name, style: text.headlineSmall!.copyWith(color: draft.leftOut ? c.dim : null)),
                  if (draft.leftOut)
                    Text('Left out. Tap to put it back.', style: text.bodySmall!.copyWith(color: c.dim)),
                  const SizedBox(height: 4),
                  ExerciseLine(
                    [for (final e in draft.routine.exercises) pictureId(data.exercises[e.exerciseId]!)],
                    height: 100,
                    faded: {
                      if (draft.leftOut)
                        for (final e in draft.routine.exercises) pictureId(data.exercises[e.exerciseId]!),
                    },
                    padding: EdgeInsets.zero,
                  ),
                ],
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
          child: Text('Tap one to change it. You can do that any time.', style: text.bodySmall!.copyWith(color: c.dim)),
        ),
      ],
    );
  }
}
