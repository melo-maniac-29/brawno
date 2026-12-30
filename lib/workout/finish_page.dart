import 'package:fit_app/library/wording.dart';
import 'package:fit_app/progress/records.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/workout/done_page.dart';
import 'package:fit_app/workout/amount.dart';
import 'package:fit_app/workout/open_workout.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/team/session.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/rows.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/sections.dart';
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

  /// Ends the workout, then leaves it for [then], or for the tabs.
  Future<void> _end(Future<bool> Function() end, {Widget? then}) async {
    if (_ending) return;
    _ending = true;
    if (await end() && mounted) {
      final navigator = Navigator.of(context)..popUntil((route) => route.isFirst);
      if (then != null) navigator.push(MaterialPageRoute<void>(builder: (_) => then));
    }
    _ending = false;
  }

  Future<void> _save() async {
    // Read before saving, as afterwards this workout holds the bests.
    final before = <String, List<ExerciseRecord>>{};
    if (!await attempt(context, () async {
          for (final one in newRecords(_workout)) {
            before[one.exercise.id] = await store.exerciseRecords(id: one.exercise.id);
          }
        }) ||
        !mounted) {
      return;
    }
    final name = _name.text.trim();
    await _end(
      () => _model.finish(
        name: name,
        notes: _notes.text.trim(),
        endedMs: widget.endedMs,
        updateRoutine: widget.check.routineChanged && _updateRoutine,
      ),
      then: DonePage(_workout, name: name.isEmpty ? _workout.name : name, endedMs: widget.endedMs, before: before),
    );
  }

  Future<void> _discard() async {
    final sure = await confirm(
      context,
      title: 'Discard this workout?',
      body: 'Nothing from it is kept.',
      action: 'Discard',
      cancel: 'Keep it',
    );
    if (!sure || !mounted) return;
    final cut = (team?.attached ?? false) && !team!.connected;
    final messenger = ScaffoldMessenger.of(context);
    await _end(_model.discard);
    if (cut) showNote(messenger, othersLater);
  }

  /// What was done of one exercise, such as `3 × 25 kg`.
  String _summary(WorkoutExercise row) {
    final done = [
      for (final s in row.sets)
        if (s.doneAtMs != null) s.values,
    ];
    if (done.isEmpty) return 'Not done';
    // A warm-up or stretch is told by how long or how many, not by how many sets.
    if (row.section != Section.workout) {
      if (done.last.durationS case final held?) return shortTime(held);
      if (done.last.reps case final reps?) return plural(reps, 'rep');
    }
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
    final check = widget.check;
    final time = timeBetween(_workout.startedMs, widget.endedMs);
    final done = check.done;
    // Sets are what is trained.
    final trained = _workout.exercises
        .where((e) => e.section == Section.workout)
        .expand((e) => e.sets)
        .where((s) => s.doneAtMs != null)
        .length;
    final undone = check.undone;
    const side = EdgeInsets.symmetric(horizontal: 24);

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageTop(back: true, action: SlantButton('Discard', _discard)),
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (done == 0)
                      const Say('No sets are done yet.')
                    else ...[
                      Say(trained > 0 ? '${plural(trained, 'set')} in $time.' : '$time.'),
                      NewRecords(_workout),
                      if (undone > 0)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(24, 0, 20, 8),
                          child: SizedBox(
                            width: double.infinity,
                            // Large words put the button under them.
                            child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 16,
                              children: [
                                Text(
                                  '${plural(undone, 'set')} ${undone == 1 ? 'is' : 'are'} not done',
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                                SlantButton('Go back', () => Navigator.pop(context)),
                              ],
                            ),
                          ),
                        ),
                      ...inSections(
                        _workout.exercises.where(
                          (e) => e.section == Section.workout || e.sets.any((s) => s.doneAtMs != null),
                        ),
                        (e) => e.section,
                        (row) => _exercise(context, row),
                      ),
                      Padding(
                        padding: side,
                        child: Labelled(
                          'Name',
                          child: TextField(
                            controller: _name,
                            textCapitalization: TextCapitalization.sentences,
                            onChanged: (v) => _model.draftName = v,
                          ),
                        ),
                      ),
                      if (_noting)
                        Padding(
                          padding: side,
                          child: Labelled(
                            'Note',
                            child: TextField(
                              controller: _notes,
                              minLines: 2,
                              maxLines: 5,
                              textCapitalization: TextCapitalization.sentences,
                              onChanged: (v) => _model.draftNotes = v,
                            ),
                          ),
                        )
                      else
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: SlantButton('Add a note', () => setState(() => _noting = true), icon: Icons.add),
                          ),
                        ),
                      if (check.routineChanged)
                        SwitchRow(
                          'Update the routine?',
                          under: 'You changed its exercises or sets today.',
                          value: _updateRoutine,
                          onChanged: (on) => setState(() => _updateRoutine = on),
                        ),
                    ],
                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
              child: done > 0 ? MainButton('Save workout', _save) : MainButton('Go back', () => Navigator.pop(context)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _exercise(BuildContext context, WorkoutExercise row) => PictureRow(
    picture: pictureId(row.exercise),
    name: row.exercise.name,
    under: _summary(row),
    faded: row.sets.every((s) => s.doneAtMs == null),
  );
}
