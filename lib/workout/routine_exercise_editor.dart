/// One exercise of a workout, on a page of its own: how many sets and reps, and what else it asks.
library;

import 'dart:math';

import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_picker.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/workout/routine_draft.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// What a number of a set is, how it is written and read, and how far a tap moves it.
typedef _Amount = ({
  String name,
  String unit,
  String Function(int) format,
  int? Function(String) parse,
  int? Function(SetDraft) get,
  void Function(SetDraft, int?) set,
  int step,

  /// Where a tap begins when nothing is written yet.
  int first,
  TextInputType keyboard,
});

class SetsPage extends StatefulWidget {
  const SetsPage(
    this.entry, {
    super.key,
    required this.name,
    required this.onChange,
    required this.onRemove,
    this.onEarlier,
    this.onLater,
    this.weights = true,
  });

  /// The name over the numbers: the short one, or the full one beside another with the same.
  final String name;

  /// What a trainer sends has no weights: they are the client's own.
  final bool weights;
  final ExerciseDraft entry;

  /// Every change to the workout goes through this, so leaving can ask first.
  final void Function(VoidCallback change) onChange;
  final VoidCallback onRemove;

  /// One place up or down in its part, for whom dragging is hard. Null at the ends.
  final VoidCallback? onEarlier;
  final VoidCallback? onLater;

  @override
  State<SetsPage> createState() => _SetsPageState();
}

class _SetsPageState extends State<SetsPage> {
  ExerciseDraft get entry => widget.entry;
  Exercise get exercise => entry.exercise;

  /// A row for each set. So from the start where they are not alike.
  late var _each = !entry.alike;

  void _change(VoidCallback change) {
    widget.onChange(change);
    setState(() {});
  }

  bool get _workout => entry.section == Section.workout;
  bool get _weighted => widget.weights && fieldsFor(exercise).contains(Field.weight);

  List<_Amount> get _amounts {
    final fields = fieldsFor(exercise);
    final miles = settings.value.miles;
    final carry = isLoadedCarry(exercise);
    final far = distanceUnit(miles: miles, short: carry);
    return [
      if (fields.contains(Field.reps))
        (
          name: 'Times',
          unit: 'times',
          format: (v) => '$v',
          parse: parseReps,
          get: (s) => s.reps,
          set: (s, v) => s.reps = v,
          step: 1,
          first: 10,
          keyboard: TextInputType.number,
        ),
      if (fields.contains(Field.duration))
        (
          name: 'Time',
          unit: '',
          format: formatSeconds,
          parse: parseTime,
          get: (s) => s.duration,
          set: (s, v) => s.duration = v,
          step: 5,
          first: 30,
          keyboard: TextInputType.datetime,
        ),
      if (fields.contains(Field.distance))
        (
          name: 'Distance',
          unit: far,
          format: (v) => formatDistance(v, miles: miles, short: carry),
          parse: (t) => parseDistance(t, miles: miles, short: carry),
          get: (s) => s.distance,
          set: (s, v) => s.distance = v,
          // 5 m, or a tenth of a kilometre or mile.
          step: carry ? 5 : (miles ? 161 : 100),
          first: carry ? 20 : (miles ? 1609 : 1000),
          keyboard: const TextInputType.numberWithOptions(decimal: true),
        ),
    ];
  }

  /// "10 to 12 reps", "30 s", or "" where nothing is written.
  String _value(_Amount amount, SetDraft set) {
    final from = amount.get(set);
    if (from == null) return '';
    final to = amount.name == 'Times' && set.repsMax != null && set.repsMax != from ? set.repsMax : null;
    return to == null ? amount.format(from) : '${amount.format(from)} to ${amount.format(to)}';
  }

  String _weightText(int? grams) => grams == null
      ? 'As last time'
      : '${formatWeight(grams, pounds: settings.value.pounds)} ${weightUnit(pounds: settings.value.pounds)}';

  SetDraft _newSet() =>
      entry.sets.lastOrNull?.copy() ?? SetDraft(type: SetType.normal, rest: _workout ? settings.value.restS : 0);

  void _addSet() => _change(() => entry.sets.add(_newSet()..type = SetType.normal));

  void _takeLast() => _change(() => entry.sets.remove(entry.work.last));

  /// The smallest a tap on minus leaves.
  int _least(_Amount amount) => amount.step == 1 ? 1 : amount.step;

  String _label(_Amount amount) => amount.name == 'Distance' ? '${amount.name} in ${amount.unit}' : amount.name;

  /// One step. Both ends of a range move together.
  void _bump(SetDraft set, _Amount amount, int by) {
    final from = amount.get(set);
    final next = from == null ? amount.first : max(_least(amount), from + by);
    amount.set(set, next);
    if (amount.name == 'Times' && set.repsMax != null && from != null) set.repsMax = set.repsMax! + next - from;
  }

  /// Every worked set; a warm-up set keeps its own numbers.
  void _step(_Amount amount, int by) => _change(() {
    for (final set in entry.work) {
      _bump(set, amount, by);
    }
  });

  VoidCallback? _less(SetDraft set, _Amount amount, VoidCallback less) =>
      (amount.get(set) ?? 0) > _least(amount) ? less : null;

  /// "From" and "to" for reps, one number for the rest. One alone is allowed.
  Future<void> _type(_Amount amount, List<SetDraft> sets) async {
    final first = sets.first;
    final typed = await openSheet<(int?, int?)>(
      context,
      (context) => _Numbers(
        _label(amount),
        keyboard: amount.keyboard,
        format: amount.format,
        parse: amount.parse,
        from: amount.get(first),
        to: amount.name == 'Times' ? first.repsMax : null,
        range: amount.name == 'Times',
      ),
    );
    if (typed == null) return;
    var (from, to) = typed;
    if (from == null) (from, to) = (to, null);
    // Upside down is meant the other way round.
    if (to != null && to < from!) (from, to) = (to, from);
    _change(() {
      for (final set in sets) {
        amount.set(set, from);
        if (amount.name == 'Times') set.repsMax = to == from ? null : to;
      }
    });
  }

  Future<void> _typeWeight(List<SetDraft> sets) async {
    // Where they differ no one of them is shown, and only what is typed or chosen changes them.
    final mixed = sets.map((s) => s.grams).toSet().length > 1;
    final typed = await openSheet<(int?, int?)>(
      context,
      (context) => _Numbers(
        'Weight in ${weightUnit(pounds: settings.value.pounds)}',
        keyboard: const TextInputType.numberWithOptions(decimal: true),
        format: (v) => formatWeight(v, pounds: settings.value.pounds),
        parse: (t) => parseWeight(t, pounds: settings.value.pounds),
        from: mixed ? null : sets.first.grams,
        none: 'As last time',
        mixed: mixed,
      ),
    );
    if (typed == null) return;
    _change(() {
      for (final set in sets) {
        set.grams = typed.$1;
      }
    });
  }

  Future<int?> _chooseRest(int? current) => choose(context, 'Rest', [
    for (final rest in [0, 15, 30, 45, 60, 75, 90, 105, 120, 150, 180, 210, 240, 300]) (restText(rest), rest),
  ], current: current);

  Future<void> _rest(List<SetDraft> sets) async {
    final rests = sets.map((s) => s.rest).toSet();
    final rest = await _chooseRest(rests.length == 1 ? rests.single : null);
    if (rest == null) return;
    _change(() {
      for (final set in sets) {
        set.rest = rest;
      }
    });
  }

  Future<void> _others() async {
    if (entry.alternatives.isNotEmpty) {
      // -1 adds one; any other answer takes that one out.
      final answer = await choose(context, 'If the machine is taken', [
        for (final (i, a) in entry.alternatives.indexed) ('Take ${a.name} out', i),
        ('Add another', -1),
      ]);
      if (answer == null) return;
      if (answer >= 0) return _change(() => entry.alternatives.removeAt(answer));
    }
    if (!mounted) return;
    final ids = await pickExercises(context, single: true);
    if (ids.isEmpty || !mounted) return;
    final id = ids.single;
    if (id == exercise.id || entry.alternatives.any((a) => a.id == id)) return;
    await attempt(context, () async {
      final added = await store.exercise(id: id);
      _change(() => entry.alternatives.add(added));
    });
  }

  Future<void> _note() async {
    final note = await openSheet<String>(context, (context) => _Note(entry.notes));
    if (note != null && note != entry.notes) _change(() => entry.notes = note);
  }

  String _setName(int at) {
    final set = entry.sets[at];
    if (set.type == SetType.warmUp) return 'Warm-up set';
    final number = entry.sets.take(at + 1).where((s) => s.type != SetType.warmUp).length;
    return switch (set.type) {
      SetType.drop => 'Set $number, lighter set',
      SetType.failure => 'Set $number, all you can',
      _ => 'Set $number',
    };
  }

  String _setValue(SetDraft set) => [
    if (_weighted && set.grams != null) _weightText(set.grams),
    for (final amount in _amounts)
      if (_value(amount, set) case final value when value.isNotEmpty)
        [value, amount.unit].where((p) => p.isNotEmpty).join(' '),
  ].join(', ');

  /// The sheet of one set.
  Future<void> _set(SetDraft set) async {
    final name = _setName(entry.sets.indexOf(set));
    await openSheet<void>(
      context,
      (context) => StatefulBuilder(
        builder: (context, redraw) {
          void again() {
            if (context.mounted) redraw(() {});
          }

          void type(SetType type) {
            _change(() => set.type = type);
            again();
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SheetTitle(name),
                if (_workout)
                  for (final (kind, label, under) in const [
                    (SetType.normal, 'A usual set', null),
                    (SetType.warmUp, 'Warm-up set', 'Easy, before the others'),
                    (SetType.drop, 'Lighter set', 'Less weight, no rest first'),
                    (SetType.failure, 'All you can', 'As many as you can do well'),
                  ])
                    SheetOption(null, label, () => type(kind), under: under, selected: set.type == kind),
                for (final amount in _amounts)
                  _Step(
                    _label(amount),
                    _value(amount, set),
                    onLess: _less(set, amount, () {
                      _change(() => _bump(set, amount, -amount.step));
                      again();
                    }),
                    onMore: () {
                      _change(() => _bump(set, amount, amount.step));
                      again();
                    },
                    onTap: () async {
                      await _type(amount, [set]);
                      again();
                    },
                  ),
                if (_weighted)
                  ValueRow(
                    'Weight',
                    value: _weightText(set.grams),
                    onTap: () async {
                      await _typeWeight([set]);
                      again();
                    },
                  ),
                if (_workout)
                  ValueRow(
                    'Rest after it',
                    value: restText(set.rest),
                    onTap: () async {
                      await _rest([set]);
                      again();
                    },
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: QuietAction('Take the set out', () {
                      Navigator.pop(context);
                      _change(() => entry.sets.remove(set));
                    }),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// The first usual set stands for all of them; warm-up sets stay.
  void _allTheSame() {
    _change(() {
      final model = entry.work.where((s) => s.type == SetType.normal).firstOrNull ?? entry.work.firstOrNull;
      if (model == null) return;
      for (final (i, set) in entry.sets.indexed) {
        if (set.type != SetType.warmUp) entry.sets[i] = model.copy()..type = SetType.normal;
      }
    });
    setState(() => _each = false);
  }

  Widget _action(String label, VoidCallback onTap) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 24),
    child: Align(alignment: Alignment.centerLeft, child: QuietAction(label, onTap)),
  );

  @override
  Widget build(BuildContext context) {
    final work = entry.work.toList();
    final warm = entry.sets.length - work.length;
    final rests = entry.sets.map((s) => s.rest).toSet();
    final weights = (work.isEmpty ? entry.sets : work).map((s) => s.grams).toSet();
    final notes = entry.notes.trim();
    return SubPage(
      top: const PageHead(),
      foot: BigButton('Done', () => Navigator.pop(context)),
      child: ListView(
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 16),
            child: Headline(widget.name, AppType.question.copyWith(fontSize: 40), header: true),
          ),
          if (!_each) ...[
            _Step(
              'Sets',
              '${work.length}',
              under: warm > 0 ? 'and ${plural(warm, 'warm-up set')}' : 'Rounds, with a rest between',
              onLess: work.length > 1 ? _takeLast : null,
              onMore: _addSet,
            ),
            if (work.isNotEmpty)
              for (final amount in _amounts)
                _Step(
                  _label(amount),
                  _value(amount, work.first),
                  under: amount.name == 'Times' ? 'How often in each set' : null,
                  onLess: _less(work.first, amount, () => _step(amount, -amount.step)),
                  onMore: () => _step(amount, amount.step),
                  onTap: () => _type(amount, work),
                ),
            if (entry.sets.isNotEmpty) _action('Make the sets different', () => setState(() => _each = true)),
          ] else ...[
            for (final (i, set) in entry.sets.indexed)
              ValueRow(_setName(i), key: set.key, value: _setValue(set), onTap: () => _set(set)),
            _action('Add a set', () => _change(() => entry.sets.add(_newSet()))),
            if (work.isNotEmpty) _action('Make them all the same', _allTheSame),
          ],
          const SizedBox(height: 8),
          // A warm-up or a stretch is just done: no rests or stand-ins to set.
          if (_workout && entry.sets.isNotEmpty)
            ValueRow(
              'Rest',
              value: rests.length > 1 ? 'Mixed' : restText(rests.single),
              onTap: () => _rest(entry.sets),
            ),
          if (_weighted && entry.sets.isNotEmpty)
            ValueRow(
              'Weight',
              value: weights.length > 1 ? 'Mixed' : _weightText(weights.single),
              onTap: () => _typeWeight(work.isEmpty ? entry.sets : work),
            ),
          if (_workout)
            ValueRow(
              'If the machine is taken',
              value: switch (entry.alternatives.length) {
                0 => 'None',
                1 => '1 other',
                final n => '$n others',
              },
              onTap: _others,
            ),
          ValueRow('Note', value: notes.isEmpty ? 'None' : null, under: notes.isEmpty ? null : notes, onTap: _note),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Wrap(
              spacing: 28,
              children: [
                for (final (label, move) in [('Do it earlier', widget.onEarlier), ('Do it later', widget.onLater)])
                  if (move != null)
                    QuietAction(label, () {
                      Navigator.pop(context);
                      move();
                    }),
              ],
            ),
          ),
          _action('Take the exercise out', () {
            Navigator.pop(context);
            widget.onRemove();
          }),
        ],
      ),
    );
  }
}

/// A name with its value under it, and minus and plus. A tap on the value types it.
class _Step extends StatelessWidget {
  const _Step(this.name, this.value, {this.under, this.onLess, this.onMore, this.onTap});
  final String name, value;
  final String? under;
  final VoidCallback? onLess, onMore, onTap;

  @override
  Widget build(BuildContext context) {
    final dim = AppType.small.copyWith(color: context.colors.dim);
    final shown = value.isEmpty ? 'Up to you' : value;
    final words = Semantics(
      container: true,
      button: onTap != null,
      label: '$name, $shown',
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(name, style: dim),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  shown,
                  style: AppType.weight(600, 56).copyWith(letterSpacing: -2, height: 1.05),
                  textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
                ),
              ),
              if (under != null) Text(under!, style: dim),
            ],
          ),
        ),
      ),
    );
    final buttons = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [StepButton(Glyphs.minus, 'Less, $name', onLess), StepButton(Glyphs.plus, 'More, $name', onMore)],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 4, 16, 4),
      // With large words the buttons go below.
      child: isBigText(context)
          ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [words, buttons])
          : Row(
              children: [
                Expanded(child: words),
                buttons,
              ],
            ),
    );
  }
}

/// Typing a number, or "from" and "to". [none] is a way to leave it unwritten.
class _Numbers extends StatefulWidget {
  const _Numbers(
    this.title, {
    required this.keyboard,
    required this.format,
    required this.parse,
    required this.from,
    this.to,
    this.range = false,
    this.none,
    this.mixed = false,
  });
  final String title;
  final TextInputType keyboard;
  final String Function(int) format;
  final int? Function(String) parse;
  final int? from, to;
  final bool range;
  final String? none;

  /// The sets differ, so "Done" with no number typed leaves each as it is.
  final bool mixed;

  @override
  State<_Numbers> createState() => _NumbersState();
}

class _NumbersState extends State<_Numbers> {
  late final _from = TextEditingController(text: _shown(widget.from));
  late final _to = TextEditingController(text: _shown(widget.to));

  String _shown(int? value) => value == null ? '' : widget.format(value);

  @override
  void dispose() {
    _from.dispose();
    _to.dispose();
    super.dispose();
  }

  /// An empty field is no number; one that cannot be read keeps the old one.
  int? _read(TextEditingController field, int? old) {
    final text = field.text.trim();
    if (text.isEmpty) return null;
    // Text shown rounded must not overwrite the exact value it came from.
    if (text == _shown(old)) return old;
    return widget.parse(text) ?? old;
  }

  void _done() {
    final typed = (_read(_from, widget.from), _read(_to, widget.to));
    Navigator.pop(context, widget.mixed && typed == (null, null) ? null : typed);
  }

  @override
  Widget build(BuildContext context) {
    Widget field(String label, TextEditingController text, {bool first = false}) => TextField(
      controller: text,
      autofocus: first,
      keyboardType: widget.keyboard,
      style: AppType.weight(600, 20),
      inputFormatters: [LengthLimitingTextInputFormatter(8)],
      decoration: InputDecoration(labelText: label),
      onSubmitted: (_) => _done(),
    );
    return SingleChildScrollView(
      padding: EdgeInsets.only(bottom: 8 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetTitle(widget.title),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: widget.range
                ? Row(
                    spacing: 16,
                    children: [
                      Expanded(child: field('From', _from, first: true)),
                      Expanded(child: field('To', _to)),
                    ],
                  )
                : field(widget.title, _from, first: true),
          ),
          if (widget.none case final none?)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Align(
                alignment: Alignment.centerLeft,
                child: QuietAction(none, () => Navigator.pop(context, (null, null))),
              ),
            ),
          Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 0), child: BigButton('Done', _done)),
        ],
      ),
    );
  }
}

class _Note extends StatefulWidget {
  const _Note(this.note);
  final String note;

  @override
  State<_Note> createState() => _NoteState();
}

class _NoteState extends State<_Note> {
  late final _text = TextEditingController(text: widget.note);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.only(bottom: 8 + MediaQuery.viewInsetsOf(context).bottom),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SheetTitle('Note'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: TextField(
            controller: _text,
            autofocus: true,
            minLines: 2,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: BigButton('Done', () => Navigator.pop(context, _text.text)),
        ),
      ],
    ),
  );
}
