import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/workout/amount.dart';
import 'package:fit_app/workout/note_sheet.dart';
import 'package:fit_app/workout/number_pad.dart';
import 'package:fit_app/workout/set_words.dart';
import 'package:fit_app/you/workout_edit_page.dart';
import 'package:material_ui/material_ui.dart';

/// One exercise of a finished workout being corrected: a row for each set. What is done here is kept
/// only by the Save of the workout.
class WorkoutExercisePage extends StatefulWidget {
  const WorkoutExercisePage(this.row, {super.key, required this.changed, required this.takeOut});
  final EditedExercise row;
  final VoidCallback changed, takeOut;

  @override
  State<WorkoutExercisePage> createState() => _WorkoutExercisePageState();
}

class _WorkoutExercisePageState extends State<WorkoutExercisePage> {
  EditedExercise get _row => widget.row;

  void _change(VoidCallback change) {
    setState(change);
    widget.changed();
  }

  /// "Set 2", or "Warm-up set", which is not counted.
  String _name(int at) {
    if (_row.sets[at].type == SetType.warmUp) return 'Warm-up set';
    return 'Set ${_row.sets.take(at + 1).where((s) => s.type != SetType.warmUp).length}';
  }

  String _numbers(Values v) {
    final line = setLine(_row.exercise, v).replaceAll('\n', ' ');
    return line.isEmpty ? '–' : line;
  }

  String? _kind(SetType type) => switch (type) {
    SetType.drop => 'Lighter set',
    SetType.failure => 'All you can',
    SetType.normal || SetType.warmUp => null,
  };

  Future<void> _set(int at) async {
    final set = _row.sets[at];
    final values = await openSheet<Values>(context, (_) => _SetSheet(_row.exercise, _name(at), set.values));
    if (values != null && mounted) _change(() => set.values = values);
  }

  Future<void> _takeSet() async {
    final chosen = await chooseOption<EditedSet>(
      context,
      title: 'Take a set out',
      options: [for (final (i, s) in _row.sets.indexed) (s, null, _name(i), _numbers(s.values))],
    );
    if (chosen != null && mounted) _change(() => _row.sets.remove(chosen));
  }

  Future<void> _note() async {
    final said = await showNoteSheet(context, _row.notes, clear: _row.notes.isNotEmpty);
    if (said != null && mounted) _change(() => _row.notes = said.text?.trim() ?? '');
  }

  @override
  Widget build(BuildContext context) => SubPage(
    top: const PageHead(),
    foot: BigButton('Done', () => Navigator.pop(context)),
    child: ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        PageTitle(_row.exercise.name),
        for (final (i, s) in _row.sets.indexed)
          ValueRow(_name(i), under: _kind(s.type), value: _numbers(s.values), onTap: () => _set(i)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Wrap(
            spacing: 32,
            children: [
              QuietAction('Add a set', () => _change(_row.addSet)),
              if (_row.sets.isNotEmpty) QuietAction('Take a set out', _takeSet),
            ],
          ),
        ),
        FieldRow('Note', _row.notes.isEmpty ? 'None' : _row.notes, _note),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Align(
            alignment: Alignment.centerLeft,
            child: QuietAction('Take the exercise out', () {
              widget.takeOut();
              Navigator.pop(context);
            }),
          ),
        ),
      ],
    ),
  );
}

/// The numbers of one set, with minus and plus, and the pad a tap away. Gives them back on OK.
class _SetSheet extends StatefulWidget {
  const _SetSheet(this.exercise, this.name, this.values);
  final Exercise exercise;
  final String name;
  final Values values;

  @override
  State<_SetSheet> createState() => _SetSheetState();
}

class _SetSheetState extends State<_SetSheet> {
  late var _values = widget.values;

  Future<void> _type(Amount amount) async {
    final number = await openSheet<int>(
      context,
      (_) => NumberPad(amount, amount.of(_values), title: '${widget.exercise.name}, ${widget.name.toLowerCase()}'),
    );
    if (number != null && mounted) setState(() => _values = amount.put(_values, number));
  }

  Widget _number(BuildContext context, Field field) {
    final e = widget.exercise;
    final amount = Amount(e, field);
    final value = amount.of(_values);
    final text = value == null ? '–' : amount.text(value);
    final unit = unitOf(e, field);
    final large = isBigText(context);
    final says = '${value == null ? 'No' : text} ${spokenUnit(e, field)}'.trim();
    final label = Semantics(
      container: true,
      button: true,
      label: '$says, type a number',
      onTap: () => _type(amount),
      excludeSemantics: true,
      child: InkWell(
        onTap: () => _type(amount),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56, minWidth: double.infinity),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: 8,
            children: [
              Flexible(
                child: Headline(text, AppType.number(text.length, large: large).copyWith(fontSize: large ? 52 : 66)),
              ),
              if (unit.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(unit, style: AppType.weight(600, 18).copyWith(color: context.colors.dim, height: 1.1)),
                ),
            ],
          ),
        ),
      ),
    );
    Widget button(int by) => StepButton(
      by < 0 ? Glyphs.minus : Glyphs.plus,
      '${by > 0
          ? 'More'
          : field == Field.reps
          ? 'Fewer'
          : 'Less'} ${changes(e, field)}',
      () => setState(() => _values = amount.put(_values, amount.step(amount.of(_values), by))),
      wide: large,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 4),
      child: large
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 4,
              children: [
                label,
                Row(
                  spacing: 8,
                  children: [
                    Expanded(child: button(-1)),
                    Expanded(child: button(1)),
                  ],
                ),
              ],
            )
          : Row(
              spacing: 4,
              children: [
                Expanded(child: label),
                button(-1),
                button(1),
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.only(top: 24, bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Headline(widget.name, AppType.sheet, header: true),
        ),
        for (final field in fieldsFor(widget.exercise)) _number(context, field),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: BigButton('OK', () => Navigator.pop(context, _values)),
        ),
      ],
    ),
  );
}
