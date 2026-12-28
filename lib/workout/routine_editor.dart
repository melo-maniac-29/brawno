import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_picker.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// One planned set while it is being edited.
class _Set {
  _Set({required this.type, required this.rest, this.grams, this.reps, this.repsMax, this.duration, this.distance});

  _Set.of(PlannedSet s)
    : type = s.setType,
      rest = s.restS,
      grams = s.target.weightGrams,
      reps = s.target.reps,
      repsMax = s.repsMax,
      duration = s.target.durationS,
      distance = s.target.distanceM;

  SetType type;
  int rest;
  int? grams, reps, repsMax, duration, distance;
  final key = UniqueKey();

  _Set copy() =>
      _Set(type: type, rest: rest, grams: grams, reps: reps, repsMax: repsMax, duration: duration, distance: distance);

  PlannedSet get planned => PlannedSet(
    setType: type,
    restS: rest,
    target: Values(weightGrams: grams, reps: reps, durationS: duration, distanceM: distance),
    // A range that only repeats its start is not a range.
    repsMax: repsMax == reps ? null : repsMax,
  );
}

class _Entry {
  _Entry(this.exercise, this.sets, {this.notes = '', List<Exercise>? alternatives}) : alternatives = alternatives ?? [];

  final Exercise exercise;
  final List<_Set> sets;
  String notes;
  final List<Exercise> alternatives;
  var open = false;
  final key = UniqueKey();
}

/// Makes a new routine, or changes the one with [id].
class RoutineEditor extends StatefulWidget {
  const RoutineEditor({super.key, this.id});
  final int? id;

  @override
  State<RoutineEditor> createState() => _RoutineEditorState();
}

class _RoutineEditorState extends State<RoutineEditor> {
  final _name = TextEditingController();
  final _entries = <_Entry>[];
  var _loading = true;
  String? _error;
  var _changed = false;
  var _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final id = widget.id;
    try {
      if (id != null) {
        final routine = (await store.routines()).firstWhere(
          (r) => r.id == id,
          orElse: () => throw StateError('That routine does not exist'),
        );
        _name.text = routine.name;
        for (final e in routine.exercises) {
          _entries.add(
            _Entry(
              await store.exercise(id: e.exerciseId),
              [for (final s in e.sets) _Set.of(s)],
              notes: e.notes,
              alternatives: [for (final a in e.alternatives) await store.exercise(id: a)],
            ),
          );
        }
      }
    } on Object catch (e) {
      _error = errorText(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  void _change(VoidCallback change) => setState(() {
    change();
    _changed = true;
  });

  Future<void> _save() async {
    final upsideDown = _entries.any(
      (e) => e.sets.any((s) => s.repsMax != null && (s.reps == null || s.repsMax! < s.reps!)),
    );
    if (upsideDown) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('A rep range needs a first number that is not more than the last.')));
      return;
    }
    if (_saving) return;
    _saving = true;
    final saved = await attempt(context, () async {
      await store.saveRoutine(
        routine: Routine(
          id: widget.id ?? 0,
          name: _name.text,
          exercises: [
            for (final e in _entries)
              RoutineExercise(
                exerciseId: e.exercise.id,
                notes: e.notes.trim(),
                sets: [for (final s in e.sets) s.planned],
                alternatives: [for (final a in e.alternatives) a.id],
              ),
          ],
        ),
      );
    });
    _saving = false;
    if (!saved) return;
    if (mounted) Navigator.pop(context);
    dataChanged.value++;
  }

  Future<void> _leave() async {
    final discard = await confirm(
      context,
      title: 'Discard changes?',
      body: 'This routine stays as it was.',
      action: 'Discard',
      cancel: 'Keep editing',
    );
    if (discard && mounted) Navigator.pop(context);
  }

  Future<void> _add() async {
    final ids = await pickExercises(context);
    if (ids.isEmpty || !mounted) return;
    await attempt(context, () async {
      final added = [for (final id in ids) await store.exercise(id: id)];
      _change(() {
        for (final e in added) {
          _entries.add(_Entry(e, [for (var i = 0; i < 3; i++) _Set(type: SetType.normal, rest: settings.value.restS)]));
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_changed,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) _leave();
    },
    child: Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            TopBar(
              left: TextAction('Cancel', () => Navigator.maybePop(context)),
              right: TextAction('Save', _loading || _error != null ? null : _save),
            ),
            Expanded(child: _body(context)),
          ],
        ),
      ),
    ),
  );

  Widget _body(BuildContext context) {
    if (_loading) return const SizedBox();
    if (_error != null) return Padding(padding: const EdgeInsets.all(20), child: Text(_error!));
    return ReorderableListView.builder(
      buildDefaultDragHandles: false,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      header: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
        child: TextField(
          controller: _name,
          textCapitalization: TextCapitalization.sentences,
          style: Theme.of(context).textTheme.titleLarge,
          onChanged: (_) => _change(() {}),
          decoration: fieldDecoration(context, hint: 'Routine name'),
        ),
      ),
      footer: Ruled(
        child: Align(alignment: Alignment.centerLeft, child: TextAction('Add exercises', _add)),
      ),
      itemCount: _entries.length,
      onReorderItem: (from, to) => _change(() => _entries.insert(to, _entries.removeAt(from))),
      itemBuilder: _entry,
    );
  }

  Widget _entry(BuildContext context, int index) {
    final entry = _entries[index];
    final e = entry.exercise;
    final c = context.colors;
    final rests = entry.sets.map((s) => s.rest).toSet();
    return Material(
      key: entry.key,
      color: c.bg,
      child: Container(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: c.line)),
        ),
        padding: const EdgeInsets.only(top: 8, bottom: 8),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 20, right: 6),
              child: Row(
                children: [
                  SizedBox(width: 62, height: 56, child: ExerciseImage(pictureId(e))),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(e.name, style: Theme.of(context).textTheme.titleSmall),
                        Text(_summary(entry), style: Theme.of(context).textTheme.bodySmall!.copyWith(color: c.dim)),
                      ],
                    ),
                  ),
                  ReorderableDragStartListener(
                    index: index,
                    child: Semantics(
                      label: 'Drag to reorder ${e.name}',
                      child: SizedBox.square(dimension: 48, child: Icon(Icons.drag_handle, color: c.dim)),
                    ),
                  ),
                ],
              ),
            ),
            _setting(
              context,
              'Rest',
              entry.sets.isEmpty
                  ? 'No sets'
                  : rests.length > 1
                  ? 'Mixed'
                  : restText(rests.single),
              entry.sets.isEmpty
                  ? null
                  : () async {
                      final rest = await _chooseRest(rests.length == 1 ? rests.single : null);
                      if (rest == null) return;
                      _change(() {
                        for (final s in entry.sets) {
                          s.rest = rest;
                        }
                      });
                    },
            ),
            _setting(
              context,
              'If taken',
              entry.alternatives.isEmpty ? 'Add' : entry.alternatives.map((a) => a.name).join(', '),
              () => _alternatives(entry),
            ),
            if (entry.open) ..._details(context, entry),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextAction(
                  entry.open ? 'Hide sets' : 'Edit sets',
                  () => setState(() => entry.open = !entry.open),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// "3 sets of 8 to 12" when they are all alike, otherwise "3 sets".
  String _summary(_Entry entry) {
    final count = plural(entry.sets.length, 'set');
    final each = {
      for (final s in entry.sets)
        if (entry.exercise.kind case Kind.duration || Kind.distanceDuration)
          s.duration == null ? '' : formatSeconds(s.duration!)
        else if (s.reps != null)
          s.repsMax == null || s.repsMax == s.reps ? '${s.reps}' : '${s.reps} to ${s.repsMax}'
        else
          '',
    };
    return each.length == 1 && each.single.isNotEmpty ? '$count of ${each.single}' : count;
  }

  Widget _setting(BuildContext context, String label, String value, VoidCallback? onTap) => Semantics(
    button: true,
    child: InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 16,
          children: [
            Text(label, style: TextStyle(color: context.colors.dim)),
            Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    ),
  );

  Future<int?> _chooseRest(int? current) => choose(context, 'Rest', [
    for (final rest in [0, 15, 30, 45, 60, 75, 90, 105, 120, 150, 180, 210, 240, 300]) (restText(rest), rest),
  ], current: current);

  Future<void> _alternatives(_Entry entry) async {
    if (entry.alternatives.isNotEmpty) {
      // -1 adds one; any other answer removes that one.
      final answer = await choose(context, 'If ${entry.exercise.name} is taken', [
        for (final (i, a) in entry.alternatives.indexed) ('Remove ${a.name}', i),
        ('Add another', -1),
      ]);
      if (answer == null) return;
      if (answer >= 0) return _change(() => entry.alternatives.removeAt(answer));
    }
    if (!mounted) return;
    final ids = await pickExercises(context, single: true);
    if (ids.isEmpty || !mounted) return;
    final id = ids.single;
    if (id == entry.exercise.id || entry.alternatives.any((a) => a.id == id)) return;
    await attempt(context, () async {
      final added = await store.exercise(id: id);
      _change(() => entry.alternatives.add(added));
    });
  }

  List<Widget> _details(BuildContext context, _Entry entry) => [
    for (final (i, set) in entry.sets.indexed) _setRow(context, entry, i, set),
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextAction(
            'Add set',
            () => _change(
              () => entry.sets.add(
                entry.sets.lastOrNull?.copy() ?? _Set(type: SetType.normal, rest: settings.value.restS),
              ),
            ),
          ),
          TextFormField(
            initialValue: entry.notes,
            minLines: 1,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (text) => _change(() => entry.notes = text),
            decoration: fieldDecoration(context, hint: 'Notes'),
          ),
          TextAction('Remove exercise', () => _change(() => _entries.remove(entry)), danger: true),
        ],
      ),
    ),
  ];

  Widget _setRow(BuildContext context, _Entry entry, int index, _Set set) {
    final kind = entry.exercise.kind;
    final s = settings.value;
    final name = 'Set ${index + 1}';
    final width = MediaQuery.textScalerOf(context).scale(84).clamp(84.0, 150.0);
    Widget field(
      String label,
      String unit,
      int? value,
      String Function(int) format,
      int? Function(String) parse,
      ValueChanged<int?> save, {
      TextInputType keyboard = const TextInputType.numberWithOptions(decimal: true),
    }) => SizedBox(
      width: width,
      child: _NumberField(
        label: '$name $label',
        unit: unit,
        value: value,
        format: format,
        parse: parse,
        keyboard: keyboard,
        onChanged: (v) => _change(() => save(v)),
      ),
    );
    final fields = fieldsFor(entry.exercise);
    final carry = isLoadedCarry(entry.exercise);
    return Padding(
      key: set.key,
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: width * 0.8,
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextAction(switch (set.type) {
                  SetType.normal => name,
                  SetType.warmUp => 'Warm-up',
                  SetType.drop => 'Drop set',
                  SetType.failure => 'Failure',
                }, () => _setOptions(entry, set, name)),
              ),
            ),
            if (fields.contains(Field.weight))
              field(
                switch (kind) {
                  Kind.bodyweightAdded => 'added weight in ${weightUnit(pounds: s.pounds)}',
                  Kind.bodyweightAssisted => 'assistance in ${weightUnit(pounds: s.pounds)}',
                  _ => 'weight in ${weightUnit(pounds: s.pounds)}',
                },
                weightUnit(pounds: s.pounds),
                set.grams,
                (v) => formatWeight(v, pounds: s.pounds),
                (t) => parseWeight(t, pounds: s.pounds),
                (v) => set.grams = v,
              ),
            if (fields.contains(Field.reps)) ...[
              field(
                'reps',
                'reps',
                set.reps,
                (v) => '$v',
                parseReps,
                (v) => set.reps = v,
                keyboard: TextInputType.number,
              ),
              field(
                'reps up to',
                'max',
                set.repsMax,
                (v) => '$v',
                parseReps,
                (v) => set.repsMax = v,
                keyboard: TextInputType.number,
              ),
            ],
            if (fields.contains(Field.distance))
              field(
                'distance in ${distanceUnit(miles: s.miles, short: carry)}',
                distanceUnit(miles: s.miles, short: carry),
                set.distance,
                (v) => formatDistance(v, miles: s.miles, short: carry),
                (t) => parseDistance(t, miles: s.miles, short: carry),
                (v) => set.distance = v,
              ),
            if (fields.contains(Field.duration))
              field(
                'time',
                'time',
                set.duration,
                formatSeconds,
                parseTime,
                (v) => set.duration = v,
                keyboard: TextInputType.datetime,
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _setOptions(_Entry entry, _Set set, String name) async {
    final answer = await choose<Object>(context, name, [
      ('Normal', SetType.normal),
      ('Warm-up', SetType.warmUp),
      ('Drop set', SetType.drop),
      ('Failure', SetType.failure),
      ('Rest: ${restText(set.rest)}', 'rest'),
      ('Clear targets', 'clear'),
      ('Remove set', 'remove'),
    ], current: set.type);
    if (answer == null) return;
    if (answer is SetType) return _change(() => set.type = answer);
    if (answer == 'remove') return _change(() => entry.sets.remove(set));
    if (answer == 'clear') {
      return _change(() => set.grams = set.reps = set.repsMax = set.duration = set.distance = null);
    }
    if (!mounted) return;
    final rest = await _chooseRest(set.rest);
    if (rest != null) _change(() => set.rest = rest);
  }
}

/// A number that can be typed. Text that is not one leaves the value as it was
/// when typing began.
class _NumberField extends StatefulWidget {
  const _NumberField({
    required this.label,
    required this.unit,
    required this.value,
    required this.format,
    required this.parse,
    required this.keyboard,
    required this.onChanged,
  });

  /// What a screen reader says.
  final String label;
  final String unit;
  final int? value;
  final String Function(int) format;
  final int? Function(String) parse;
  final TextInputType keyboard;
  final ValueChanged<int?> onChanged;

  @override
  State<_NumberField> createState() => _NumberFieldState();
}

class _NumberFieldState extends State<_NumberField> {
  late final _text = TextEditingController(text: _shown);
  final _focus = FocusNode();
  int? _before;

  String get _shown => widget.value == null ? '' : widget.format(widget.value!);

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (_focus.hasFocus) {
        _before = widget.value;
        _text.selection = TextSelection(baseOffset: 0, extentOffset: _text.text.length);
      } else {
        _text.text = _shown;
      }
    });
  }

  @override
  void didUpdateWidget(_NumberField old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && _text.text != _shown) _text.text = _shown;
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Semantics(
        label: widget.label,
        child: TextField(
          controller: _text,
          focusNode: _focus,
          keyboardType: widget.keyboard,
          textAlign: TextAlign.center,
          inputFormatters: [LengthLimitingTextInputFormatter(8)],
          onChanged: (text) => widget.onChanged(widget.parse(text) ?? _before),
          decoration: fieldDecoration(context),
        ),
      ),
      ExcludeSemantics(
        child: Center(
          child: Text(widget.unit, style: Theme.of(context).textTheme.labelSmall!.copyWith(color: context.colors.dim)),
        ),
      ),
    ],
  );
}
