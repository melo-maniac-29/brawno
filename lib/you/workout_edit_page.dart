import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_picker.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/workout/note_sheet.dart';
import 'package:fit_app/workout/sections.dart';
import 'package:fit_app/you/past_workout_page.dart' show inOrder;
import 'package:fit_app/you/workout_exercise_page.dart';
import 'package:material_ui/material_ui.dart';

/// A set being corrected.
class EditedSet {
  EditedSet(this.id, this.type, this.restS, this.doneAtMs, this.values);
  final int id, restS;
  final SetType type;
  final int? doneAtMs;
  Values values;
}

/// An exercise being corrected.
class EditedExercise {
  EditedExercise(this.id, this.exercise, this.notes, this.alternatives, this.sets, {this.section = Section.workout});
  final Section section;
  final int id;
  final Exercise exercise;
  final List<String> alternatives;
  final List<EditedSet> sets;
  String notes;

  /// A new set copies the one above it.
  void addSet() {
    final above = sets.lastOrNull;
    sets.add(
      EditedSet(
        0,
        above?.type ?? SetType.normal,
        above?.restS ?? settings.value.restS,
        null,
        above?.values ?? const Values(),
      ),
    );
  }
}

/// Corrects a finished workout. Nothing is saved until Save, which saves it all at once.
class WorkoutEditPage extends StatefulWidget {
  const WorkoutEditPage(this.workout, {super.key, this.now = DateTime.now, this.pick = pickExercises});
  final Workout workout;
  final DateTime Function() now;
  final Future<List<String>> Function(BuildContext context) pick;

  @override
  State<WorkoutEditPage> createState() => _WorkoutEditPageState();
}

class _WorkoutEditPageState extends State<WorkoutEditPage> {
  late var _name = widget.workout.name;
  late var _notes = widget.workout.notes;
  late var _started = widget.workout.startedMs;
  late var _ended = widget.workout.endedMs ?? widget.workout.startedMs;
  late final _exercises = [
    for (final e in widget.workout.exercises)
      EditedExercise(e.id, e.exercise, e.notes, e.alternatives, [
        for (final s in e.sets) EditedSet(s.id, s.setType, s.restS, s.doneAtMs, s.values),
      ], section: e.section),
  ];
  late final String _before;
  var _saving = false;

  @override
  void initState() {
    super.initState();
    _before = _snapshot();
  }

  String _snapshot() => [
    _name,
    _notes,
    _started,
    _ended,
    for (final e in _exercises)
      [
        e.id,
        e.exercise.id,
        e.notes,
        for (final s in e.sets) [s.id, s.values.weightGrams, s.values.reps, s.values.durationS, s.values.distanceM],
      ],
  ].toString();

  bool get _changed => _snapshot() != _before;

  Future<void> _save() async {
    if (_saving) return;
    _saving = true;
    try {
      await store.editWorkout(
        workout: Workout(
          id: widget.workout.id,
          name: _name,
          startedMs: _started,
          endedMs: _ended,
          notes: _notes,
          exercises: [
            for (final e in _exercises)
              WorkoutExercise(
                id: e.id,
                exercise: e.exercise,
                section: e.section,
                skipped: false,
                notes: e.notes,
                alternatives: e.alternatives,
                sets: [
                  for (final s in e.sets)
                    WorkoutSet(
                      id: s.id,
                      setType: s.type,
                      values: s.values,
                      restS: s.restS,
                      doneAtMs: s.doneAtMs,
                      records: const [],
                    ),
                ],
              ),
          ],
        ),
      );
    } catch (error) {
      _saving = false;
      if (mounted) showError(context, error);
      return;
    }
    dataChanged.value++;
    if (mounted) Navigator.pop(context);
  }

  Future<void> _leave() async {
    final yes = await confirm(context, title: 'Leave without saving?', action: 'Leave', cancel: 'Keep editing');
    if (yes && mounted) Navigator.pop(context);
  }

  Future<void> _open(EditedExercise e) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            WorkoutExercisePage(e, changed: () => setState(() {}), takeOut: () => setState(() => _exercises.remove(e))),
      ),
    );
  }

  Future<void> _addExercises() async {
    final ids = await widget.pick(context);
    final added = <EditedExercise>[];
    try {
      for (final id in ids) {
        final exercise = await store.exercise(id: id);
        if (!mounted) return;
        final row = EditedExercise(0, exercise, '', const [], [])..addSet();
        // Before any stretching.
        final stretch = _exercises.indexWhere((e) => e.section == Section.stretch);
        setState(() => _exercises.insert(stretch < 0 ? _exercises.length : stretch, row));
        added.add(row);
      }
    } catch (error) {
      if (mounted) showError(context, error);
    }
    // Its set has no numbers yet, so one alone opens at once.
    if (added.length == 1 && mounted) await _open(added.single);
  }

  /// Asks for a date and a time. Seconds stay as they were.
  Future<int?> _pickMoment(int ms) async {
    final old = DateTime.fromMillisecondsSinceEpoch(ms);
    final now = widget.now();
    final date = await showDatePicker(
      context: context,
      initialDate: old,
      firstDate: DateTime(2000),
      lastDate: old.isAfter(now) ? old : now,
    );
    if (date == null || !mounted) return null;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(old));
    if (time == null || !mounted) return null;
    final picked = DateTime(date.year, date.month, date.day, time.hour, time.minute);
    final shown = DateTime(old.year, old.month, old.day, old.hour, old.minute);
    return ms + picked.difference(shown).inMilliseconds;
  }

  Future<void> _changeStart() async {
    final picked = await _pickMoment(_started);
    if (picked == null) return;
    setState(() {
      // The workout keeps its length.
      _ended += picked - _started;
      _started = picked;
    });
  }

  Future<void> _changeEnd() async {
    final picked = await _pickMoment(_ended);
    if (picked == null) return;
    if (picked < _started) {
      if (mounted) showError(context, 'It cannot end before it began.');
    } else {
      setState(() => _ended = picked);
    }
  }

  Future<void> _note() async {
    final said = await showNoteSheet(context, _notes, clear: _notes.isNotEmpty);
    if (said != null && mounted) setState(() => _notes = said.text?.trim() ?? '');
  }

  @override
  Widget build(BuildContext context) {
    final dim = context.colors.dim;
    return PopScope(
      canPop: !_changed,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _leave();
      },
      child: SubPage(
        top: const PageHead(),
        foot: BigButton('Save', _save),
        // Not a lazy list: the name keeps what was typed into it.
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ExcludeSemantics(
                      child: Text('Name', style: AppType.small.copyWith(color: dim)),
                    ),
                    Semantics(
                      label: 'Name',
                      child: TextFormField(
                        key: const ValueKey('name'),
                        initialValue: _name,
                        style: AppType.weight(650, 20),
                        maxLines: null,
                        textInputAction: TextInputAction.done,
                        textCapitalization: TextCapitalization.sentences,
                        // A line under the name, as the frames have it.
                        decoration: InputDecoration(
                          filled: false,
                          contentPadding: const EdgeInsets.symmetric(vertical: 8),
                          enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: context.colors.ink)),
                          focusedBorder: UnderlineInputBorder(
                            borderSide: BorderSide(color: context.colors.ink, width: 2),
                          ),
                        ),
                        onChanged: (text) => setState(() => _name = text),
                      ),
                    ),
                  ],
                ),
              ),
              FieldRow('Started', momentText(_started), _changeStart),
              FieldRow('Ended', momentText(_ended), _changeEnd),
              FieldRow('Note', _notes.isEmpty ? 'None' : _notes, _note),
              const SectionTitle('What you did'),
              for (final part in inOrder) ...[
                if (part != Section.workout && _exercises.any((e) => e.section == part)) SectionHead(sectionName(part)),
                for (final e in _exercises)
                  if (e.section == part)
                    ValueRow(
                      e.exercise.name,
                      key: ObjectKey(e),
                      value: plural(e.sets.length, 'set'),
                      onTap: () => _open(e),
                    ),
              ],
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Align(alignment: Alignment.centerLeft, child: QuietAction('Add an exercise', _addExercises)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// When it started or ended, and the note. What it says goes below where it does not fit beside its name.
class FieldRow extends StatelessWidget {
  const FieldRow(this.name, this.said, this.onTap, {super.key});
  final String name, said;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: true,
      onTapHint: 'change',
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60, minWidth: double.infinity),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              runAlignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 16,
              children: [
                Text(name, style: AppType.weight(650, 17)),
                Text(said, style: AppType.weight(650, 16)),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
