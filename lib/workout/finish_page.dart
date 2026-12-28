import 'package:fit_app/workout/amount.dart';
import 'package:fit_app/workout/open_workout.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:material_ui/material_ui.dart';

/// Names and saves the workout, or throws it away.
class FinishPage extends StatefulWidget {
  const FinishPage(this.check, this.endedMs, {super.key});

  /// What the core said when this page opened.
  final FinishCheck check;
  final int endedMs;

  @override
  State<FinishPage> createState() => _FinishPageState();
}

class _FinishPageState extends State<FinishPage> {
  final _model = live;

  // The workout is gone from the model once saved, but this page is still sliding away.
  late final Workout _workout = _model.workout!;
  late final _name = TextEditingController(text: _model.draftName ?? _workout.name);
  late final _notes = TextEditingController(text: _model.draftNotes ?? _workout.notes);
  late var _noting = _notes.text.isNotEmpty;
  var _updateRoutine = false;
  var _ending = false;

  @override
  void initState() {
    super.initState();
    _model.addListener(_report);
    _workout;
  }

  @override
  void dispose() {
    _model.removeListener(_report);
    _name.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _report() {
    if (_model.error == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) showLiveError(context);
    });
  }

  Future<void> _end(Future<bool> Function() end) async {
    if (_ending) return;
    _ending = true;
    if (await end() && mounted) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
    _ending = false;
  }

  Future<void> _save() => _end(
    () => _model.finish(
      name: _name.text.trim(),
      notes: _notes.text.trim(),
      endedMs: widget.endedMs,
      updateRoutine: widget.check.routineChanged && _updateRoutine,
    ),
  );

  Future<void> _discard() async {
    final sure = await confirm(
      context,
      title: 'Discard this workout?',
      body: 'Nothing from it is kept.',
      action: 'Discard',
      cancel: 'Keep it',
    );
    if (sure) await _end(_model.discard);
  }

  /// What was done of one exercise, such as `3 × 25 kg`.
  String _summary(WorkoutExercise row) {
    final done = [
      for (final s in row.sets)
        if (s.doneAtMs != null) s.values,
    ];
    if (done.isEmpty) return 'Not done';
    // The most of the first thing that is logged: weight, reps, distance or time.
    final amount = Amount(row.exercise, fieldsFor(row.exercise).first);
    final values = [for (final v in done) ?amount.of(v)];
    if (values.isEmpty) return plural(done.length, 'set');
    final most = values.reduce((a, b) => a > b ? a : b);
    final unit = amount.field == Field.duration ? '' : ' ${amount.unit}';
    return '${done.length} × ${amount.text(most)}$unit';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final check = widget.check;
    final minutes = ((widget.endedMs - _workout.startedMs) / 60000).round();
    final done = check.done;
    final undone = check.undone;
    const side = EdgeInsets.symmetric(horizontal: 20);

    InputDecoration field(String label) => InputDecoration(
      labelText: label,
      filled: true,
      fillColor: c.up,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: c.line),
      ),
    );

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                children: [TextAction('Back', () => Navigator.pop(context)), TextAction('Discard', _discard)],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
                      child: Text(
                        done == 0
                            ? 'No sets are done yet.'
                            : '${plural(done, 'set')} in ${minutes < 1 ? 1 : minutes} min.',
                        style: text.headlineMedium,
                      ),
                    ),
                    if (done > 0) ...[
                      ExerciseLine([
                        for (final e in _workout.exercises)
                          if (e.sets.any((s) => s.doneAtMs != null)) e.exercise.id,
                      ]),
                      if (undone > 0)
                        Padding(
                          padding: side,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 60),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${plural(undone, 'set')} ${undone == 1 ? 'is' : 'are'} not done',
                                    style: TextStyle(color: c.hotText, fontWeight: FontWeight.w700),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                TextAction('Go back', () => Navigator.pop(context)),
                              ],
                            ),
                          ),
                        ),
                      for (final row in _workout.exercises)
                        Padding(
                          padding: side,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 48),
                            child: Row(
                              children: [
                                Expanded(flex: 3, child: Text(row.exercise.name)),
                                const SizedBox(width: 12),
                                Flexible(
                                  flex: 2,
                                  child: Text(
                                    _summary(row),
                                    textAlign: TextAlign.end,
                                    style: TextStyle(color: c.dim),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                        child: TextField(
                          controller: _name,
                          decoration: field('Name'),
                          textCapitalization: TextCapitalization.sentences,
                          onChanged: (v) => _model.draftName = v,
                        ),
                      ),
                      Padding(
                        padding: side,
                        child: _noting
                            ? Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: TextField(
                                  controller: _notes,
                                  decoration: field('Note'),
                                  minLines: 2,
                                  maxLines: 5,
                                  textCapitalization: TextCapitalization.sentences,
                                  onChanged: (v) => _model.draftNotes = v,
                                ),
                              )
                            : Align(
                                alignment: Alignment.centerLeft,
                                child: TextAction('Add a note', () => setState(() => _noting = true)),
                              ),
                      ),
                      if (check.routineChanged)
                        SwitchListTile(
                          contentPadding: side,
                          title: const Text('Update the routine?'),
                          subtitle: const Text('You changed its exercises or sets today.'),
                          value: _updateRoutine,
                          onChanged: (on) => setState(() => _updateRoutine = on),
                        ),
                    ],
                    const SizedBox(height: 12),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: done > 0 ? MainButton('Save workout', _save) : MainButton('Go back', () => Navigator.pop(context)),
            ),
          ],
        ),
      ),
    );
  }
}
