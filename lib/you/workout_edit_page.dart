import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_picker.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

class _Set {
  _Set(this.id, this.type, this.restS, this.doneAtMs, Values v)
    : weight = v.weightGrams,
      reps = v.reps,
      time = v.durationS,
      distance = v.distanceM;

  final int id, restS;
  final SetType type;
  final int? doneAtMs;
  int? weight, reps, time, distance;

  Values get values => Values(weightGrams: weight, reps: reps, durationS: time, distanceM: distance);
}

class _Exercise {
  _Exercise(this.id, this.exercise, this.notes, this.alternatives, this.sets);
  final int id;
  final Exercise exercise;
  final List<String> alternatives;
  final List<_Set> sets;
  String notes;
}

/// Changes a finished workout. Nothing is saved until Save, which saves it all at once.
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
      _Exercise(e.id, e.exercise, e.notes, e.alternatives, [
        for (final s in e.sets) _Set(s.id, s.setType, s.restS, s.doneAtMs, s.values),
      ]),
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
        for (final s in e.sets) [s.id, s.weight, s.reps, s.time, s.distance],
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
                notes: e.notes,
                alternatives: e.alternatives,
                sets: [
                  for (final s in e.sets)
                    WorkoutSet(id: s.id, setType: s.type, values: s.values, restS: s.restS, doneAtMs: s.doneAtMs),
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
    final yes = await confirm(
      context,
      title: 'Discard your changes?',
      action: 'Discard changes',
      cancel: 'Keep editing',
    );
    if (yes && mounted) Navigator.pop(context);
  }

  /// A new set copies the one above it.
  void _addSet(_Exercise e) => setState(() {
    final above = e.sets.lastOrNull;
    e.sets.add(
      _Set(
        0,
        above?.type ?? SetType.normal,
        above?.restS ?? settings.value.restS,
        null,
        above?.values ?? const Values(),
      ),
    );
  });

  Future<void> _addExercises() async {
    final ids = await widget.pick(context);
    try {
      for (final id in ids) {
        final exercise = await store.exercise(id: id);
        if (!mounted) return;
        final added = _Exercise(0, exercise, '', const [], []);
        _exercises.add(added);
        _addSet(added);
      }
    } catch (error) {
      if (mounted) showError(context, error);
    }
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
      if (mounted) showError(context, 'A workout cannot end before it starts');
    } else {
      setState(() => _ended = picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = Theme.of(context).textTheme.titleLarge!;
    return PopScope(
      canPop: !_changed,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _leave();
      },
      child: SubPage(
        top: TopBar(left: TextAction('Cancel', () => Navigator.maybePop(context)), right: TextAction('Save', _save)),
        // Not a lazy list: every field keeps what was typed into it.
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _padded(
                TextFormField(
                  key: const ValueKey('name'),
                  initialValue: _name,
                  style: title,
                  maxLines: null,
                  textInputAction: TextInputAction.done,
                  decoration: _boxed(context, 'Workout name'),
                  onChanged: (text) => setState(() => _name = text),
                ),
              ),
              _moment('Started', _started, _changeStart),
              _moment('Ended', _ended, _changeEnd),
              for (final e in _exercises) KeyedSubtree(key: ObjectKey(e), child: _exercise(context, e)),
              Ruled(minHeight: 56, child: TextAction('Add exercises', _addExercises)),
              _padded(
                TextFormField(
                  key: const ValueKey('notes'),
                  initialValue: _notes,
                  maxLines: null,
                  decoration: _boxed(context, 'Notes'),
                  onChanged: (text) => setState(() => _notes = text),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Widget _padded(Widget child) =>
      Padding(padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8), child: child);

  Widget _moment(String label, int ms, VoidCallback onTap) => MergeSemantics(
    child: Semantics(
      button: true,
      child: Ruled(
        minHeight: 52,
        onTap: onTap,
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            children: [
              Text(label),
              Text(momentText(ms), style: const TextStyle(fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _exercise(BuildContext context, _Exercise e) {
    final at = _exercises.indexOf(e);
    final name = e.exercise.name;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: context.colors.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            spacing: 14,
            children: [
              SizedBox(width: 62, height: 56, child: ExerciseImage(e.exercise.id)),
              Expanded(child: Text(name, style: Theme.of(context).textTheme.titleSmall)),
              IconButton(
                tooltip: 'Remove $name',
                onPressed: () => setState(() => _exercises.remove(e)),
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
          for (final (i, s) in e.sets.indexed) KeyedSubtree(key: ObjectKey(s), child: _set(context, e, s, at, i)),
          if (e.notes.isNotEmpty || widget.workout.exercises.any((w) => w.id == e.id && w.notes.isNotEmpty))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: TextFormField(
                initialValue: e.notes,
                maxLines: null,
                decoration: _boxed(context, 'Notes for this exercise'),
                onChanged: (text) => setState(() => e.notes = text),
              ),
            ),
          TextAction('Add set', () => _addSet(e)),
        ],
      ),
    );
  }

  Widget _set(BuildContext context, _Exercise e, _Set s, int exercise, int i) {
    final units = settings.value;
    final unit = weightUnit(pounds: units.pounds);
    final kind = e.exercise.kind;

    Widget field(
      String id,
      String label,
      int? value,
      String Function(int) format,
      int? Function(String) parse,
      void Function(int?) keep, {
      TextInputType keyboard = const TextInputType.numberWithOptions(decimal: true),
    }) {
      return Expanded(
        child: _NumberField(
          fieldKey: ValueKey('$id $exercise $i'),
          label: label,
          value: value,
          format: format,
          parse: parse,
          keyboard: keyboard,
          onChanged: (v) => setState(() => keep(v)),
        ),
      );
    }

    Widget weight(String sign) => field(
      'weight',
      '$sign$unit',
      s.weight,
      (v) => formatWeight(v, pounds: units.pounds),
      (t) => parseWeight(t, pounds: units.pounds),
      (v) => s.weight = v,
    );
    Widget reps() => field('reps', 'reps', s.reps, (v) => '$v', parseReps, (v) => s.reps = v);
    final carry = isLoadedCarry(e.exercise);
    Widget distance() => field(
      'distance',
      carry ? 'm' : (units.miles ? 'miles' : 'km'),
      s.distance,
      (v) => formatDistance(v, miles: units.miles, short: carry),
      (t) => parseDistance(t, miles: units.miles, short: carry),
      (v) => s.distance = v,
    );
    Widget time() =>
        field('time', 'time', s.time, formatSeconds, parseTime, (v) => s.time = v, keyboard: TextInputType.datetime);

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        spacing: 8,
        children: [
          SizedBox(
            width: 20,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '${i + 1}',
                semanticsLabel: 'Set ${i + 1}',
                style: TextStyle(color: context.colors.dim),
              ),
            ),
          ),
          for (final of in fieldsFor(e.exercise))
            switch (of) {
              Field.weight => weight(switch (kind) {
                Kind.bodyweightAdded => '+',
                Kind.bodyweightAssisted => '−',
                _ => '',
              }),
              Field.reps => reps(),
              Field.duration => time(),
              Field.distance => distance(),
            },
          IconButton(
            tooltip: 'Remove set ${i + 1} of ${e.exercise.name}',
            onPressed: () => setState(() => e.sets.remove(s)),
            icon: const Icon(Icons.close),
          ),
        ],
      ),
    );
  }
}

InputDecoration _boxed(BuildContext context, String label) {
  final c = context.colors;
  OutlineInputBorder border(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: color),
  );
  return InputDecoration(
    labelText: label,
    labelStyle: TextStyle(color: c.dim),
    floatingLabelStyle: TextStyle(color: c.dim),
    filled: true,
    fillColor: c.up,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
    enabledBorder: border(c.line),
    focusedBorder: border(c.ink),
  );
}

/// A number typed by hand. Anything that is not a valid number keeps the value from before,
/// and leaving the field shows that value again.
class _NumberField extends StatefulWidget {
  const _NumberField({
    required this.fieldKey,
    required this.label,
    required this.value,
    required this.format,
    required this.parse,
    required this.keyboard,
    required this.onChanged,
  });

  final Key fieldKey;
  final String label;
  final int? value;
  final String Function(int) format;
  final int? Function(String) parse;
  final TextInputType keyboard;
  final ValueChanged<int?> onChanged;

  @override
  State<_NumberField> createState() => _NumberFieldState();
}

class _NumberFieldState extends State<_NumberField> {
  late final _text = TextEditingController(text: _shown(widget.value));
  final _focus = FocusNode();

  /// The value from before the current typing.
  late int? _kept = widget.value;

  String _shown(int? value) => value == null ? '' : widget.format(value);

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (_focus.hasFocus) {
        _kept = widget.value;
        _text.selection = TextSelection(baseOffset: 0, extentOffset: _text.text.length);
      } else {
        _text.text = _shown(widget.value);
      }
    });
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    key: widget.fieldKey,
    controller: _text,
    focusNode: _focus,
    keyboardType: widget.keyboard,
    decoration: _boxed(context, widget.label),
    // Text shown rounded must not overwrite the exact value it came from.
    onChanged: (text) => widget.onChanged(text == _shown(_kept) ? _kept : widget.parse(text) ?? _kept),
  );
}
