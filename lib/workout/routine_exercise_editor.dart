import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_picker.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/number_field.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/routine_draft.dart';
import 'package:material_ui/material_ui.dart';

/// One exercise of the routine being edited: its rest, its stand-ins and its sets.
class RoutineExerciseEditor extends StatelessWidget {
  const RoutineExerciseEditor(
    this.entry, {
    super.key,
    required this.index,
    required this.onChange,
    required this.onToggle,
    required this.onRemove,
    this.weights = true,
  });
  final bool weights;
  final ExerciseDraft entry;

  /// Its place in the list, for dragging.
  final int index;

  /// Every change to the routine goes through this, so leaving can ask first.
  final void Function(VoidCallback change) onChange;

  /// Shows or hides the sets. Not a change to the routine.
  final VoidCallback onToggle;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final e = entry.exercise;
    final c = context.colors;
    final rests = entry.sets.map((s) => s.rest).toSet();
    return Material(
      color: c.bg,
      child: Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.only(top: 16),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: c.line)),
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 24, right: 8),
              child: Row(
                children: [
                  SizedBox(width: 64, height: 56, child: ExerciseImage(pictureId(e))),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(e.name, style: Theme.of(context).textTheme.titleSmall),
                        Text(entry.summary, style: Theme.of(context).textTheme.bodySmall!.copyWith(color: c.dim)),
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
            // A warm-up or a stretch is just done: no rests or stand-ins to set.
            if (entry.section == Section.workout) ...[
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
                        final rest = await _chooseRest(context, rests.length == 1 ? rests.single : null);
                        if (rest == null) return;
                        onChange(() {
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
                () => _alternatives(context),
              ),
            ],
            if (entry.open) ..._details(context, entry),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextAction(entry.open ? 'Hide sets' : 'Edit sets', () => onToggle()),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _setting(BuildContext context, String label, String value, VoidCallback? onTap) => Semantics(
    button: true,
    child: InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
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

  Future<int?> _chooseRest(BuildContext context, int? current) => choose(context, 'Rest', [
    for (final rest in [0, 15, 30, 45, 60, 75, 90, 105, 120, 150, 180, 210, 240, 300]) (restText(rest), rest),
  ], current: current);

  Future<void> _alternatives(BuildContext context) async {
    if (entry.alternatives.isNotEmpty) {
      // -1 adds one; any other answer removes that one.
      final answer = await choose(context, 'If ${entry.exercise.name} is taken', [
        for (final (i, a) in entry.alternatives.indexed) ('Remove ${a.name}', i),
        ('Add another', -1),
      ]);
      if (answer == null) return;
      if (answer >= 0) return onChange(() => entry.alternatives.removeAt(answer));
    }
    if (!context.mounted) return;
    final ids = await pickExercises(context, single: true);
    if (ids.isEmpty || !context.mounted) return;
    final id = ids.single;
    if (id == entry.exercise.id || entry.alternatives.any((a) => a.id == id)) return;
    await attempt(context, () async {
      final added = await store.exercise(id: id);
      onChange(() => entry.alternatives.add(added));
    });
  }

  List<Widget> _details(BuildContext context, ExerciseDraft entry) => [
    for (final (i, set) in entry.sets.indexed) _setRow(context, entry, i, set),
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextAction(
            'Add set',
            () => onChange(
              () => entry.sets.add(
                entry.sets.lastOrNull?.copy() ?? SetDraft(type: SetType.normal, rest: settings.value.restS),
              ),
            ),
          ),
          TextFormField(
            initialValue: entry.notes,
            minLines: 1,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (text) => onChange(() => entry.notes = text),
            decoration: const InputDecoration(hintText: 'Notes'),
          ),
          TextAction('Remove exercise', () => onRemove()),
        ],
      ),
    ),
  ];

  Widget _setRow(BuildContext context, ExerciseDraft entry, int index, SetDraft set) {
    final kind = entry.exercise.kind;
    final s = settings.value;
    final name = 'Set ${index + 1}';
    final width = MediaQuery.textScalerOf(context).scale(76).clamp(76.0, 150.0);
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
      child: _Target(
        label: '$name $label',
        unit: unit,
        value: value,
        format: format,
        parse: parse,
        keyboard: keyboard,
        onChanged: (v) => onChange(() => save(v)),
      ),
    );
    final fields = fieldsFor(entry.exercise);
    final carry = isLoadedCarry(entry.exercise);
    return Padding(
      key: set.key,
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 4),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: width * 0.75,
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextAction(switch (set.type) {
                  SetType.normal => name,
                  SetType.warmUp => 'Warm-up set',
                  SetType.drop => 'Drop set',
                  SetType.failure => 'Failure',
                }, () => _setOptions(context, set, name)),
              ),
            ),
            if (weights && fields.contains(Field.weight))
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

  Future<void> _setOptions(BuildContext context, SetDraft set, String name) async {
    final answer = await choose<Object>(context, name, [
      if (entry.section == Section.workout) ...[
        ('Normal', SetType.normal),
        ('Warm-up set', SetType.warmUp),
        ('Drop set', SetType.drop),
        ('Failure', SetType.failure),
      ],
      ('Rest: ${restText(set.rest)}', 'rest'),
      ('Clear targets', 'clear'),
      ('Remove set', 'remove'),
    ], current: set.type);
    if (answer == null) return;
    if (answer is SetType) return onChange(() => set.type = answer);
    if (answer == 'remove') return onChange(() => entry.sets.remove(set));
    if (answer == 'clear') {
      return onChange(() => set.grams = set.reps = set.repsMax = set.duration = set.distance = null);
    }
    if (!context.mounted) return;
    final rest = await _chooseRest(context, set.rest);
    if (rest != null) onChange(() => set.rest = rest);
  }
}

/// One planned number, with its unit under it.
class _Target extends StatelessWidget {
  const _Target({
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
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Semantics(
        label: label,
        child: NumberField(
          value: value,
          format: format,
          parse: parse,
          keyboard: keyboard,
          textAlign: TextAlign.center,
          onChanged: onChanged,
          decoration: const InputDecoration(contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 12)),
        ),
      ),
      ExcludeSemantics(
        child: Center(
          child: Text(unit, style: Theme.of(context).textTheme.labelSmall!.copyWith(color: context.colors.dim)),
        ),
      ),
    ],
  );
}
