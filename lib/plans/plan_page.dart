import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/plans/wording.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/routine_draft.dart';
import 'package:fit_app/workout/routine_editor.dart';
import 'package:material_ui/material_ui.dart';

/// One routine of a plan, as it will be saved.
class Draft {
  Draft(this.routine);
  Routine routine;

  /// Not to be saved.
  var leftOut = false;
}

List<Draft> draftsOf(Plan plan) => [for (final r in plan.routines) Draft(r)];

/// What is in a plan, to look through and change before it is saved.
class PlanPage extends StatefulWidget {
  const PlanPage(this.plan, {super.key, this.drafts, this.keepBelow = false});
  final Plan plan;

  /// The routines with the changes made to them so far.
  final List<Draft>? drafts;

  /// Return to what was being done after saving, instead of going to the Workout tab.
  final bool keepBelow;

  @override
  State<PlanPage> createState() => _PlanPageState();
}

class _PlanPageState extends State<PlanPage> {
  late final _drafts = widget.drafts ?? draftsOf(widget.plan);
  var _saving = false;

  /// Why the plan was not saved. Shown above the button, which tries again.
  String? _failed;

  Future<Map<String, Exercise>> _load() => exercisesById([
    for (final d in _drafts)
      for (final e in d.routine.exercises) e.exerciseId,
  ]);

  Future<void> _use() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _failed = null;
    });
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await store.savePlan(
        routines: [
          for (final d in _drafts)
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
    if (!widget.keepBelow) return goHome(navigator);
    dataChanged.value++;
    navigator.pop();
    messenger.showSnackBar(const SnackBar(content: Text('Added to your routines.')));
  }

  Future<void> _change(Draft draft) async {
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
            builder: (context, exercises) => Column(
              children: [
                back,
                Expanded(child: _body(context, exercises)),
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
                  child: MainButton('Use this plan', _saving || _drafts.every((d) => d.leftOut) ? null : _use),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, Map<String, Exercise> exercises) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final plan = widget.plan;
    Widget words(String value, {Color? color}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Text(value, style: TextStyle(color: color)),
    );
    final moving = [
      for (final id in movingExercises([for (final d in _drafts) d.routine]))
        if (exercises[id] case final e?) pictureId(e),
    ];
    return ListView(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Semantics(header: true, child: Text(plan.title, style: text.headlineLarge)),
        ),
        words(
          '${daysAWeek(plan.days)} ${placeWords(plan.place)}, about ${planMinutes(plan.routines)} min',
          color: c.dim,
        ),
        if (plan.author.isNotEmpty) words('By ${plan.author}', color: c.dim),
        if (moving.isNotEmpty) ExcludeSemantics(child: ExerciseLine(moving, height: 128)),
        if (plan.about.isNotEmpty) ...[const SizedBox(height: 16), words(plan.about), const SizedBox(height: 16)],
        for (final draft in _drafts) ...[
          _routine(context, draft),
          if (!draft.leftOut)
            for (final entry in draft.routine.exercises)
              if (exercises[entry.exerciseId] case final e?) _exercise(context, entry, e),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
          child: Text(
            'Tap a routine to change it or leave it out. You can change it later too.',
            style: text.bodySmall!.copyWith(color: c.dim),
          ),
        ),
      ],
    );
  }

  Widget _routine(BuildContext context, Draft draft) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Ruled(
        minHeight: 72,
        onTap: () => _change(draft),
        child: SizedBox(
          width: double.infinity,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(draft.routine.name, style: text.headlineSmall!.copyWith(color: draft.leftOut ? c.dim : null)),
              Text(
                draft.leftOut ? 'Left out. Tap to put it back.' : 'Change',
                style: text.bodySmall!.copyWith(color: c.dim),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _exercise(BuildContext context, RoutineExercise entry, Exercise e) {
    final sets = ExerciseDraft(e, [for (final s in entry.sets) SetDraft.of(s)]).summary;
    return MergeSemantics(
      child: Ruled(
        minHeight: 72,
        onTap: () => openExercise(context, e.id),
        child: Row(
          spacing: 16,
          children: [
            ExcludeSemantics(child: SizedBox(width: 64, height: 56, child: ExerciseImage(pictureId(e)))),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(e.name, style: Theme.of(context).textTheme.titleSmall),
                  Text(sets, style: Theme.of(context).textTheme.bodySmall!.copyWith(color: context.colors.dim)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
