/// One set at a time: its numbers, and one button.
library;

import 'package:fit_app/library/how.dart';
import 'package:fit_app/library/model_view.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/progress/records.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/team/strip.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/sheet.dart';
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
    final bold = AppType.weight(600, 17);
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
          if (left == null) QuietAction('30 seconds more', onTap, says: '30 seconds more rest'),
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

/// The exercise in its tall pill. It moves three times, then rests; a tap plays it again.
/// The figure in its soft pill, moving.
class SetPicture extends StatefulWidget {
  const SetPicture(this.exercise, {super.key, required this.height});
  final Exercise exercise;
  final double height;

  @override
  State<SetPicture> createState() => _SetPictureState();
}

class _SetPictureState extends State<SetPicture> {
  /// Asked to play again by a screen reader, which cannot tap the picture itself.
  var _again = 0;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Picture of ${widget.exercise.name}, play again',
    excludeSemantics: true,
    onTap: () => setState(() => _again++),
    child: Container(
      width: widget.height * 2 / 3,
      height: widget.height,
      padding: const EdgeInsets.all(10),
      decoration: ShapeDecoration(color: context.colors.up, shape: const StadiumBorder()),
      child: ExerciseImage(key: ValueKey(_again), pictureId(widget.exercise), height: widget.height - 20, moving: true),
    ),
  );
}

/// The sets side by side: what was lifted in those done, the one in hand dark, those to come soft.
class SetPills extends StatelessWidget {
  const SetPills({super.key, required this.row, required this.current, this.only});
  final WorkoutExercise row;
  final int? current;

  /// Instead of the pills, where an exercise of one set says where it is in its part.
  final String? only;

  /// "45 x 10", or what else the set has.
  String _lifted(Values v) {
    final e = row.exercise;
    final weight = fieldsFor(e).contains(Field.weight) ? v.weightGrams : null;
    final reps = v.reps;
    if (weight != null && reps != null) return '${Amount(e, Field.weight).text(weight)} x $reps';
    return setLine(e, v);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    var number = 0;
    // Larger than this, the pills would push the numbers off the page.
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4);
    Widget pill(String words, {bool done = false, bool now = false}) {
      final (back, ink) = now
          ? (c.ink, c.bg)
          : done
          ? (Skies.done.outer, AppColors.light.ink)
          : (c.up, c.ink);
      return Container(
        constraints: const BoxConstraints(minHeight: 42),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: ShapeDecoration(color: back, shape: const StadiumBorder()),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            if (done) Glyph(Glyphs.check, size: 17, stroke: 3, color: ink),
            Flexible(
              child: Text(
                words,
                textScaler: scaler,
                style: AppType.weight(600, 16).copyWith(color: ink, height: 1.2),
              ),
            ),
          ],
        ),
      );
    }

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (only != null)
          pill(only!, now: true)
        else
          for (final set in row.sets)
            () {
              final warmUp = set.setType == SetType.warmUp;
              if (!warmUp) number++;
              final done = set.doneAtMs != null, now = set.id == current;
              final name = warmUp ? 'Warm-up' : 'Set $number';
              final lifted = done ? _lifted(set.values) : '';
              return pill(lifted.isEmpty ? name : lifted, done: done, now: now);
            }(),
      ],
    );
  }
}

class SetPage extends StatelessWidget {
  const SetPage(
    this.actions, {
    super.key,
    required this.row,
    required this.at,
    required this.editing,
    required this.undo,
    this.restLine,
  });
  final WorkoutActions actions;
  final WorkoutExercise row;

  /// Negative when the exercise has no set.
  final int at;

  /// A done set gone back to.
  final bool editing;
  final bool undo;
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
    final how = small || side || _large(context) ? null : howText(row.exercise);
    // On a small phone the numbers come before the picture: "How to do it" has it.
    final picture = !small && !side && !_large(context) && hasClip(row.exercise.clipId);
    final name = Headline(
      headingName(live.workout!, row.exercise),
      AppType.next.copyWith(fontSize: small ? 28 : 32, height: 1.05),
      header: true,
    );
    final top = [
      ?restLine,
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
        child: Row(
          spacing: 12,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  readAt(1, name),
                  if (how != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: readAt(1.1, Text(how, style: AppType.text.copyWith(color: context.colors.dim))),
                    ),
                ],
              ),
            ),
            if (picture) readAt(1.2, SetPicture(row.exercise, key: ValueKey(row.exercise.id), height: 190)),
          ],
        ),
      ),
      _pills(context, small: small),
      if (row.notes.isNotEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: readAt(3, Text(row.notes, style: AppType.text.copyWith(color: context.colors.dim))),
        ),
      // With large words there is no room to spare: the sets sheet has it.
      if (row.lastNote case final note? when at == 0 && !_large(context))
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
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
    final middle = [_numbers(context, side: side, small: small), ?_under(context)];
    final large = _large(context);
    Widget scroll(List<Widget> children) => SingleChildScrollView(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
    final button = Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 8), child: readAt(1, _button(context)));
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
                  TeamStrip(actions.together),
                  Expanded(child: readAt(1, scroll(_stretched(top)))),
                ],
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: readAt(1, scroll(middle))),
                  readAt(2, button),
                  readAt(2.5, _textActions(context)),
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
      body: scroll([...top, ...middle, if (large) _textActions(context)]),
      foot: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [button, if (!large) readAt(2.5, _textActions(context))],
      ),
    );
  }

  static List<Widget> _stretched(List<Widget> list) => [
    for (final item in list) SizedBox(width: double.infinity, child: item),
  ];

  /// The sets as pills. A tap on them opens their sheet.
  Widget _pills(BuildContext context, {required bool small}) {
    final set = _set;
    // A warm-up or a stretch of one set says where it is in its part instead.
    final around = row.section != Section.workout && row.sets.length == 1;
    final part = live.workout!.exercises.where((e) => e.section == row.section).toList();
    final place = around ? '${part.indexWhere((e) => e.id == row.id) + 1} of ${part.length}' : null;
    final words = set == null ? 'No sets' : place ?? setRow(row.sets, at);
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
          child: Padding(
            padding: EdgeInsets.fromLTRB(24, small ? 0 : 18, 24, small ? 0 : 10),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Align(
                alignment: Alignment.centerLeft,
                heightFactor: 1,
                child: SetPills(row: row, current: set?.id, only: set == null ? 'No sets' : place),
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
    if (set == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: readAt(4, Text('No sets yet.', style: AppType.say)),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, field) in _fields.indexed)
          readAt(
            4.0 + i / 10,
            field == Field.weight && _noWeight
                ? _noWeightYet(context, small: small, side: side)
                : _number(context, field, small: small, side: side),
          ),
        if (editing && set.doneAtMs != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
            child: Text('You did this set. Change it, then Save.', style: AppType.text.copyWith(color: c.dim)),
          ),
      ],
    );
  }

  /// Where the weight will stand, the first time: what to choose.
  Widget _noWeightYet(BuildContext context, {required bool small, required bool side}) {
    final reps = _set!.values.reps;
    final warmUp = _set!.setType == SetType.warmUp;
    final title = warmUp ? 'Choose a light weight' : 'Choose a weight';
    // Two more than asked for: nobody new should go to their limit.
    final help = warmUp
        ? 'about half of what you will lift'
        : reps == null
        ? 'a light one to start'
        : 'one you could lift ${reps + 2} times';
    return Semantics(
      container: true,
      button: true,
      label: '$title, $help',
      onTap: () => actions.chooseWeight(row, at),
      excludeSemantics: true,
      child: InkWell(
        onTap: () => actions.chooseWeight(row, at),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: _large(context)
                ? 56
                : (small
                      ? 64
                      : side
                      ? 72
                      : 104),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Headline(title, AppType.next.copyWith(height: 1.1)),
                Text(help, style: AppType.say.copyWith(color: context.colors.dim)),
              ],
            ),
          ),
        ),
      ),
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
    final size = large
        ? AppType.number(text.length, large: true).fontSize!
        : small
        ? 64.0
        : side
        ? 80.0
        : 88.0;
    final style = AppType.number(1).copyWith(fontSize: size, letterSpacing: size * -0.05);
    final says = '${value == null ? 'No' : text} ${spokenUnit(exercise, field)}'.trim();
    final before = set.previous == null ? null : amount.of(set.previous!);
    final was = before == null ? null : 'was ${amount.text(before)}';
    final about = unit.isEmpty && was == null
        ? null
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (unit.isNotEmpty) Text(unit, style: AppType.weight(600, 16).copyWith(height: 1.2)),
              if (was != null) Text(was, style: AppType.small.copyWith(color: context.colors.dim)),
            ],
          );
    final label = Semantics(
      container: true,
      button: true,
      label: '$says, type a number',
      hint: was == null ? null : '$was last time',
      onTap: () => actions.type(row, at, field),
      excludeSemantics: true,
      child: InkWell(
        onTap: () => actions.type(row, at, field),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: large
                ? 56
                : (small
                      ? 64
                      : side
                      ? 72
                      : 104),
          ),
          // Large words put the unit and last time under the number where they do not fit beside it.
          child: large
              ? Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.end, children: [Headline(text, style), ?about])
              : Row(
                  spacing: 8,
                  children: [
                    Flexible(child: Headline(text, style)),
                    ?about,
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
          : 'Less'} ${changes(exercise, field)}',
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
              children: [
                Expanded(child: label),
                const SizedBox(width: 8),
                button(-1),
                const SizedBox(width: 10),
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
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
      child: readAt(
        5,
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (line.isNotEmpty) Text(line, style: AppType.text.copyWith(color: context.colors.dim)),
            if (reason != null) Text(reason, style: AppType.weight(600, 16)),
            if (record != null) Semantics(liveRegion: true, child: Text(record, style: AppType.weight(600, 16))),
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
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
      child: Wrap(
        alignment: WrapAlignment.spaceAround,
        spacing: 32,
        children: [
          readAt(1, QuietAction('How to do it', () => actions.howTo(row))),
          if (editing && set != null && set.doneAtMs != null) ...[
            readAt(2, QuietAction('Mark as not done', () => actions.notDone(set.id))),
          ] else if (row.section != Section.workout) ...[
            // A warm-up or a stretch stays quiet: one word opens what else can be done.
            readAt(2, QuietAction('More', () => _more(context))),
          ] else ...[
            if (swappable)
              readAt(
                2,
                QuietAction(
                  usesAMachine(row.exercise) ? 'Machine taken?' : 'Another exercise',
                  () => actions.swap(row),
                ),
              ),
            if (_timed && open) readAt(3, QuietAction('I did this one', () => actions.doneAlready(row, at))),
          ],
        ],
      ),
    );
  }

  /// What else a warm-up or a stretch offers.
  Future<void> _more(BuildContext context) async {
    final set = _set;
    final swappable = row.sets.isEmpty || row.sets.any((s) => s.doneAtMs == null);
    final chosen = await openSheet<VoidCallback>(context, (context) {
      Widget choice(String words, VoidCallback action) => SheetRow(
        onTap: () => Navigator.pop(context, action),
        child: Text(words, style: AppType.weight(600, 17)),
      );
      return SheetPage(headingName(live.workout!, row.exercise), [
        if (swappable)
          choice(usesAMachine(row.exercise) ? 'Machine taken?' : 'Another exercise', () => actions.swap(row)),
        choice(
          row.section == Section.warmUp ? 'Skip the warm-up' : 'Skip the stretch',
          () => actions.skipPart(row.section),
        ),
        if (_timed && set!.doneAtMs == null) choice('I did this one', () => actions.doneAlready(row, at)),
      ]);
    });
    chosen?.call();
  }

  Widget _button(BuildContext context) {
    final set = _set;
    if (set == null) return BigButton('Add a set', () => actions.addSet(row));
    if (set.doneAtMs != null) return BigButton('Save', () => actions.done(row, at));
    if (_noWeight) return BigButton('Choose a weight', () => actions.chooseWeight(row, at));
    if (_timed) return BigButton('Start', () => actions.done(row, at));
    final number = setName(row.sets, at);
    final spoken = [
      'Done',
      if (set.setType == SetType.warmUp) 'warm-up set' else if (number.isNotEmpty) 'set ${number.split(' ')[1]}',
      setLine(row.exercise, set.values, spoken: true),
    ].where((part) => part.isNotEmpty).join(', ');
    return BigButton('Done', () => actions.done(row, at), says: spoken);
  }
}
