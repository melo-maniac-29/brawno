/// One set at a time: its numbers, and one button.
library;

import 'dart:async';

import 'package:fit_app/library/how.dart';
import 'package:fit_app/library/model_view.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/progress/records.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/team/strip.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/amount.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/set_name.dart';
import 'package:fit_app/workout/set_words.dart';
import 'package:fit_app/workout/workout_page.dart';
import 'package:material_ui/material_ui.dart';

/// Larger than this, words take lines of their own.
bool _large(BuildContext context) => MediaQuery.textScalerOf(context).scale(100) > 130;

/// Where the set is in the workout: "1 of 6", or the name of its part.
String placeOf(Workout workout, WorkoutExercise row) {
  if (row.section != Section.workout) return row.section == Section.warmUp ? 'Warm-up' : 'Stretch';
  final work = workout.exercises.where((e) => e.section == Section.workout).toList();
  return '${work.indexWhere((e) => e.id == row.id) + 1} of ${work.length}';
}

/// The right end of the header: it opens the whole workout.
Widget placeButton(WorkoutActions actions, Workout workout, WorkoutExercise row) {
  final place = placeOf(workout, row);
  return QuietAction(
    place,
    actions.list,
    says: row.section == Section.workout ? 'Exercise $place, see all' : '$place, see all',
    glyph: Glyphs.list,
  );
}

/// The line under the header while resting elsewhere, and after a rest.
class RestLine extends StatelessWidget {
  const RestLine({super.key, this.left, required this.onTap});

  /// Null once the rest is over.
  final Duration? left;

  /// Makes the rest large again, or gives 30 seconds more once it is over.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bold = AppType.weight(700, 17);
    final seconds = left == null ? 0 : (left!.inMilliseconds / 1000).ceil();
    final words = left == null ? 'Rest is over' : 'Rest ${formatClock(Duration(seconds: seconds))}';
    final line = Container(
      constraints: const BoxConstraints(minHeight: 48),
      color: context.colors.up2,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        runAlignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        children: [
          Text(words, style: bold, semanticsLabel: left == null ? null : 'Rest, $seconds seconds left'),
          if (left == null) QuietAction('+30 s', onTap, says: '30 seconds more rest'),
        ],
      ),
    );
    if (left == null) return line;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(onTap: onTap, child: line),
      ),
    );
  }
}

/// The picture of the first three times. It moves three times, then rests; a tap plays it again.
class _Picture extends StatefulWidget {
  const _Picture(this.exercise, {super.key, required this.height});
  final Exercise exercise;
  final double height;

  @override
  State<_Picture> createState() => _PictureState();
}

class _PictureState extends State<_Picture> {
  Timer? _rest;
  var _moving = false;

  @override
  void initState() {
    super.initState();
    _play();
  }

  @override
  void dispose() {
    _rest?.cancel();
    super.dispose();
  }

  void _play() {
    _rest?.cancel();
    setState(() => _moving = true);
    // About three times through a movement.
    _rest = Timer(const Duration(seconds: 9), () => setState(() => _moving = false));
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Picture of ${widget.exercise.name}, play again',
    excludeSemantics: true,
    onTap: _play,
    child: InkWell(
      onTap: _play,
      child: SizedBox(
        height: widget.height,
        child: ExerciseImage(pictureId(widget.exercise), moving: _moving, large: true),
      ),
    ),
  );
}

class SetPage extends StatelessWidget {
  const SetPage(
    this.actions, {
    super.key,
    required this.row,
    required this.at,
    required this.editing,
    required this.undo,
    required this.first,
    this.restLine,
  });
  final WorkoutActions actions;
  final WorkoutExercise row;

  /// Negative when the exercise has no set.
  final int at;

  /// A done set gone back to.
  final bool editing;
  final bool undo;

  /// One of the first three times of this exercise.
  final bool first;
  final Widget? restLine;

  WorkoutSet? get _set => at < 0 ? null : row.sets[at];

  /// In a warm-up or stretch a distance is asked only where the plan or last time had one.
  List<Field> get _fields {
    final fields = fieldsFor(row.exercise);
    if (row.section == Section.workout || fields.length < 2 || _set?.values.distanceM != null) return fields;
    return [
      for (final field in fields)
        if (field != Field.distance) field,
    ];
  }

  bool get _timed => _set != null && isTimed(row.exercise, _set!.values);

  bool get _noWeight =>
      !editing &&
      _set != null &&
      row.section == Section.workout &&
      needsWeight(row.exercise) &&
      _set!.values.weightGrams == null;

  @override
  Widget build(BuildContext context) {
    final workout = live.workout!;
    final size = MediaQuery.sizeOf(context);
    final side = size.width > size.height;
    final small = size.height < 600;
    final header = WorkoutHeader(actions, undo: undo, short: small, right: placeButton(actions, workout, row));
    final middle = [_numbers(context, side: side, small: small), ?_under(context)];
    final top = [
      ?restLine,
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
        child: readAt(
          1,
          Lean(
            headingName(live.workout!, row.exercise),
            small ? AppType.exercise.copyWith(fontSize: 31) : AppType.exercise,
            header: true,
          ),
        ),
      ),
      ?_marks(context),
      if (row.notes.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
          child: readAt(3, Text(row.notes, style: AppType.text.copyWith(color: context.colors.dim))),
        ),
      // With large words there is no room to spare: the sets sheet has it.
      if (row.lastNote case final note? when at == 0 && !_large(context))
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
          child: readAt(
            3,
            Text(
              'Last note: ${note.split(RegExp(r'\s+')).join(' ')}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.text.copyWith(color: context.colors.dim),
            ),
          ),
        ),
    ];
    final large = _large(context);
    Widget scroll(List<Widget> above, List<Widget> centred, {double pad = 12, Widget? below}) => LayoutBuilder(
      builder: (context, room) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: room.maxHeight),
          // The numbers stand in the middle of what is left.
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: above),
              Padding(
                padding: EdgeInsets.symmetric(vertical: pad),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: centred),
              ),
              below ?? const SizedBox(),
            ],
          ),
        ),
      ),
    );
    final button = Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: readAt(1, _button(context, height: small || side ? 80 : 92)),
    );
    if (side) {
      // Two halves: what it is on the left, what to do on the right.
      return SafeArea(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  readAt(3, header),
                  TeamStrip(),
                  Expanded(
                    child: readAt(1, SingleChildScrollView(child: Column(children: _stretched(top)))),
                  ),
                  readAt(2, _textActions(context)),
                ],
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: readAt(1, scroll(const [], middle, pad: 0))),
                  readAt(2, button),
                ],
              ),
            ),
          ],
        ),
      );
    }
    return WorkoutFrame(
      header: header,
      // With large words the text actions scroll too, or little else would be left to see.
      body: scroll(top, middle, below: large ? _textActions(context) : null),
      foot: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [if (!large) readAt(2, _textActions(context)), button],
      ),
    );
  }

  static List<Widget> _stretched(List<Widget> list) => [
    for (final item in list) SizedBox(width: double.infinity, child: item),
  ];

  /// The sets as marks, and which this one is. It opens their sheet.
  Widget? _marks(BuildContext context) {
    final set = _set;
    final dim = AppType.text.copyWith(color: context.colors.dim);
    final single = row.sets.length == 1;
    // A warm-up or a stretch of one set says where it is in its part instead.
    final around = row.section != Section.workout && single;
    final part = live.workout!.exercises.where((e) => e.section == row.section).toList();
    final words = set == null
        ? 'No sets'
        : around
        ? '${part.indexWhere((e) => e.id == row.id) + 1} of ${part.length}'
        : setRow(row.sets, at);
    final marks = [
      for (final s in row.sets)
        (warmup: s.setType == SetType.warmUp, done: s.doneAtMs != null, current: s.id == set?.id),
    ];
    final arrow = Glyph(Glyphs.forward, size: 16, color: context.colors.dim);
    final text = words.isEmpty ? null : Text(words, style: dim);
    final large = _large(context);
    return readAt(
      2,
      Semantics(
        container: true,
        button: true,
        label: '${words.isEmpty ? 'Set' : words}, see and change the sets',
        onTap: () => actions.sets(row),
        excludeSemantics: true,
        child: InkWell(
          onTap: () => actions.sets(row),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: large
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (!around) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: SetMarks(marks)),
                        Row(
                          spacing: 10,
                          children: [
                            if (text != null) Flexible(child: text),
                            arrow,
                          ],
                        ),
                      ],
                    )
                  : Row(
                      spacing: 10,
                      children: [
                        // Many sets make the marks narrower, long words take a second line.
                        if (!around)
                          ConstrainedBox(constraints: const BoxConstraints(maxWidth: 148), child: SetMarks(marks)),
                        if (text != null) Flexible(child: text),
                        arrow,
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _numbers(BuildContext context, {required bool side, required bool small}) {
    final c = context.colors;
    final set = _set;
    final exercise = row.exercise;
    if (set == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: readAt(4, Text('No sets yet.', style: AppType.say)),
      );
    }
    final picture = first && !side && !small && !_large(context) && hasClip(exercise.clipId) && !editing;
    final how = first ? howText(exercise) : null;
    final learn = [
      if (picture) _Picture(exercise, key: ValueKey(exercise.id), height: _noWeight ? 300 : 150),
      if (how != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: readAt(4, Text(how, style: AppType.text.copyWith(fontSize: 17, height: 1.35))),
        ),
    ];
    if (_noWeight) {
      final counts = row.sets.where((s) => s.setType != SetType.warmUp).length;
      final reps = set.values.reps;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...learn,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: readAt(
              4,
              Text(
                reps == null ? '${plural(counts, 'set')}.' : '$reps times, ${plural(counts, 'set')}.',
                style: AppType.weight(700, 17),
              ),
            ),
          ),
        ],
      );
    }
    final gap = small || side ? 8.0 : 20.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...learn,
        for (final (i, field) in _fields.indexed) ...[
          if (i > 0) SizedBox(height: gap),
          readAt(4.0 + i / 10, _number(context, field, small: small, side: side)),
        ],
        if (editing && set.doneAtMs != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
            child: Text('Done already. Change it, then save.', style: AppType.text.copyWith(color: c.dim)),
          ),
      ],
    );
  }

  /// One number with its unit, and minus and plus; under it where the words are large.
  Widget _number(BuildContext context, Field field, {required bool small, required bool side}) {
    final set = _set!;
    final exercise = row.exercise;
    final amount = Amount(exercise, field);
    final value = amount.of(set.values);
    final text = value == null ? '–' : amount.text(value);
    final unit = unitOf(exercise, field);
    final large = _large(context);
    var style = AppType.number(text.length, large: large);
    if (small) style = style.copyWith(fontSize: text.length >= 4 ? 52 : 72);
    if (side) style = style.copyWith(fontSize: text.length >= 4 ? 66 : 80);
    final says = '${value == null ? 'No' : text} ${spokenUnit(exercise, field)}'.trim();
    final label = Semantics(
      container: true,
      button: true,
      label: '$says, type a number',
      onTap: () => actions.type(row, at, field),
      excludeSemantics: true,
      child: InkWell(
        onTap: () => actions.type(row, at, field),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: 8,
            children: [
              Flexible(child: Lean(text, style)),
              if (unit.isNotEmpty)
                Padding(
                  padding: EdgeInsets.only(bottom: style.fontSize! * 0.08),
                  child: Text(unit, style: AppType.weight(600, 18).copyWith(color: context.colors.dim, height: 1.1)),
                ),
            ],
          ),
        ),
      ),
    );
    Widget button(int by) => StepButton(
      by < 0 ? Glyphs.minus : Glyphs.plus,
      '${by < 0 ? 'Less' : 'More'} ${changes(exercise, field)}',
      () => actions.step(row, at, field, by),
      wide: large,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: large
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                label,
                const SizedBox(height: 4),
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

  /// The record of the set just done, for as long as "Undo" takes it back. Without a rest there is
  /// no other page to say it on.
  String? _justBest() {
    if (!undo) return null;
    for (final exercise in live.workout!.exercises) {
      for (final (i, set) in exercise.sets.indexed) {
        if (set.id != live.undoable) continue;
        final record = recordText(exercise.exercise, set);
        final name = setName(exercise.sets, i).split(', ').first;
        // Under the numbers of another set, it says which one it was.
        if (record == null || name.isEmpty) return record;
        return '${name.split(' of ').first}: ${record[0].toLowerCase()}${record.substring(1)}';
      }
    }
    return null;
  }

  /// Last time and why more is offered, or what kind of set this is.
  Widget? _under(BuildContext context) {
    final set = _set;
    if (set == null || _noWeight) return null;
    final line = underNumbers(row, at);
    final record = recordText(row.exercise, set) ?? _justBest();
    final step = row.stepUp;
    final reason = step != null && set.setType == SetType.normal && !editing ? reasonFor(row.exercise, step) : null;
    if (line.isEmpty && record == null && reason == null) return null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
      child: readAt(
        5,
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (line.isNotEmpty) Text(line, style: AppType.text.copyWith(color: context.colors.dim)),
            if (reason != null) Text(reason, style: AppType.weight(700, 16)),
            if (record != null) Semantics(liveRegion: true, child: Text(record, style: AppType.weight(700, 16))),
          ],
        ),
      ),
    );
  }

  Widget _textActions(BuildContext context) {
    final set = _set;
    final open = set != null && set.doneAtMs == null;
    final swappable = row.sets.isEmpty || row.sets.any((s) => s.doneAtMs == null);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Wrap(
        spacing: 32,
        children: [
          readAt(1, QuietAction('How to', () => actions.howTo(row))),
          if (editing && set != null && set.doneAtMs != null) ...[
            readAt(2, QuietAction('Not done', () => actions.notDone(set.id))),
          ] else ...[
            if (swappable)
              readAt(
                2,
                QuietAction(
                  usesAMachine(row.exercise) ? 'Machine taken?' : 'Another exercise',
                  () => actions.swap(row),
                ),
              ),
            if (row.section != Section.workout)
              readAt(
                2,
                QuietAction(
                  row.section == Section.warmUp ? 'Skip the warm-up' : 'Skip the stretch',
                  () => actions.skipPart(row.section),
                ),
              ),
            if (_timed && open) readAt(3, QuietAction('Done already', () => actions.doneAlready(row, at))),
          ],
        ],
      ),
    );
  }

  Widget _button(BuildContext context, {required double height}) {
    final set = _set;
    if (set == null) return BigButton('Add a set', () => actions.addSet(row), tall: true, height: height);
    if (set.doneAtMs != null) return BigButton('Save', () => actions.done(row, at), tall: true, height: height);
    if (_noWeight) return BigButton('Choose a weight', () => actions.chooseWeight(row, at), tall: true, height: height);
    if (_timed) return BigButton('Start', () => actions.done(row, at), tall: true, height: height);
    final number = setName(row.sets, at);
    final spoken = [
      'Done',
      if (set.setType == SetType.warmUp) 'warm-up set' else if (number.isNotEmpty) 'set ${number.split(' ')[1]}',
      setLine(row.exercise, set.values, spoken: true),
    ].where((part) => part.isNotEmpty).join(', ');
    return BigButton('Done', () => actions.done(row, at), tall: true, height: height, says: spoken);
  }
}
