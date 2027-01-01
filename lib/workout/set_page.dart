/// One set at a time: its numbers, and one button.
library;

import 'package:fit_app/library/how.dart';
import 'package:fit_app/progress/records.dart';
import 'package:fit_app/progress/series.dart' show daysBetween;
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/team/strip.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/sheet.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/workout/amount.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/plates.dart';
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
    final large = _large(context);
    // With little room or large words only the set in hand is shown, its numbers one under another.
    final compact = small || side || large || size.width < 360;
    final header = WorkoutHeader(actions, undo: undo, short: small, right: placeButton(actions, workout, row));
    final top = [?restLine, _title(context, small: small)];
    final middle = [..._sets(context, compact: compact, small: small, side: side), readAt(8, _textActions(context))];
    Widget scroll(List<Widget> children) => SingleChildScrollView(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
    final button = Padding(padding: footPadding, child: readAt(1, _button(context)));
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
                ],
              ),
            ),
          ],
        ),
      );
    }
    return WorkoutFrame(header: header, body: scroll([...top, ...middle]), foot: button);
  }

  /// When the workout that "last time" is read from started.
  Future<int?> _lastDay() async {
    final last = await store.exerciseHistory(
      exerciseId: row.exercise.id,
      limit: 1,
      workOnly: row.section == Section.workout,
    );
    return last.firstOrNull?.startedMs;
  }

  /// "Last Tuesday", and "Last time" until the day is known.
  String _dayWas(int? then) {
    if (then == null) return 'Last time';
    final day = dayOf(then), now = dayOf(live.workout!.startedMs);
    return switch (daysBetween(then, live.workout!.startedMs)) {
      0 => 'Earlier today',
      1 => 'Yesterday',
      <= 7 => 'Last ${weekdayNames[day.weekday - 1]}',
      _ => 'On ${day.day} ${monthName(day, now)}',
    };
  }

  /// The name, and under it what is worth knowing before the set.
  Widget _title(BuildContext context, {required bool small}) {
    final set = _set;
    final dim = AppType.say.copyWith(color: context.colors.dim);
    final size = MediaQuery.sizeOf(context);
    final how = small || size.width > size.height || _large(context) ? null : howText(row.exercise);
    final strong = AppType.say.copyWith(
      fontWeight: FontWeight.w600,
      fontVariations: const [FontVariation('wght', 600)],
    );
    final before = set?.previous == null || _noWeight ? '' : setLine(row.exercise, set!.previous!);
    final kind = set == null || _noWeight ? '' : underNumbers(row, at);
    final step = row.stepUp;
    final reason = step != null && set?.setType == SetType.normal && !editing && !_noWeight
        ? reasonFor(row.exercise, step)
        : null;
    final record = set == null || _noWeight ? null : recordText(row.exercise, set) ?? _justBest();
    return Padding(
      padding: EdgeInsets.fromLTRB(24, small ? 4 : 16, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          readAt(
            1,
            Headline(
              headingName(live.workout!, row.exercise),
              small ? AppType.question.copyWith(fontSize: 28, height: 1.1) : AppType.question,
              header: true,
            ),
          ),
          const SizedBox(height: 6),
          if (before.isNotEmpty)
            readAt(
              2,
              FutureBuilder(
                key: ValueKey(row.exercise.id),
                future: _lastDay(),
                builder: (context, at) => Text('${_dayWas(at.data)}: $before', style: dim),
              ),
            ),
          // The first three times, how it is done.
          if (how != null) readAt(2, Text(how, style: dim)),
          if (row.notes.isNotEmpty) readAt(3, Text(row.notes, style: dim)),
          // With large words there is no room to spare: the sets sheet has it.
          if (row.lastNote case final note? when at == 0 && !_large(context))
            readAt(
              3,
              Text(
                'Last note: ${note.split(RegExp(r'\s+')).join(' ')}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: dim,
              ),
            ),
          if (kind.isNotEmpty) readAt(4, Text(kind, style: dim)),
          if (set != null && !_noWeight) readAt(4, PlatesLine(row.exercise, set.values.weightGrams)),
          if (reason != null) readAt(4, Text(reason, style: strong)),
          if (record != null) readAt(4, Semantics(liveRegion: true, child: Text(record, style: strong))),
        ],
      ),
    );
  }

  static List<Widget> _stretched(List<Widget> list) => [
    for (final item in list) SizedBox(width: double.infinity, child: item),
  ];

  /// The sets, one row each, the one in hand open with its numbers. A tap on a row opens their sheet.
  List<Widget> _sets(BuildContext context, {required bool compact, required bool small, required bool side}) {
    final c = context.colors;
    final set = _set;
    final dim = AppType.say.copyWith(color: c.dim);
    Widget ruled(Widget child) => Container(
      margin: const EdgeInsets.symmetric(horizontal: 24),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: child,
    );
    // A warm-up or a stretch of one set says where it is in its part instead.
    final around = row.section != Section.workout && row.sets.length == 1;
    final part = live.workout!.exercises.where((e) => e.section == row.section).toList();
    final place = around ? '${part.indexWhere((e) => e.id == row.id) + 1} of ${part.length}' : null;
    Widget opens(String label, Widget child) => Semantics(
      container: true,
      button: true,
      label: '$label, see and change the sets',
      onTap: () => actions.sets(row),
      excludeSemantics: true,
      child: InkWell(
        onTap: () => actions.sets(row),
        child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 52), child: child),
      ),
    );
    final words = set == null ? 'No sets' : place ?? setRow(row.sets, at);
    final heading = opens(
      words.isEmpty ? 'Set' : words,
      Align(
        alignment: Alignment.centerLeft,
        heightFactor: 1,
        child: Text(words.isEmpty ? 'Set' : words, style: AppType.list),
      ),
    );
    final names = <String>[];
    var number = 0;
    for (final each in row.sets) {
      names.add(each.setType == SetType.warmUp ? 'Warm-up' : 'Set ${++number}');
    }
    Widget other(int i) {
      final each = row.sets[i];
      final done = each.doneAtMs != null;
      final line = setLine(row.exercise, each.values);
      final name = Text(names[i], style: dim);
      final value = Text(line, style: dim);
      return ruled(
        opens(
          [
            names[i],
            setLine(row.exercise, each.values, spoken: true),
            if (done) 'done',
          ].where((p) => p.isNotEmpty).join(', '),
          Row(
            spacing: 12,
            children: [
              Expanded(
                child: Wrap(alignment: WrapAlignment.spaceBetween, spacing: 12, children: [name, value]),
              ),
              SizedBox(width: 24, child: done ? Glyph(Glyphs.check, size: 20, color: c.dim) : null),
            ],
          ),
        ),
      );
    }

    final now = set == null
        ? Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            child: Text('No sets yet.', style: AppType.say),
          )
        : _numbers(context, compact: compact, small: small, side: side);
    // The numbers bring their own margin, so the hairline over this one stands alone.
    final open = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ruled(const SizedBox(width: double.infinity)),
        Padding(padding: EdgeInsets.fromLTRB(24, small ? 0 : 4, 24, 0), child: heading),
        now,
        SizedBox(height: compact ? 0 : 20),
      ],
    );
    return [
      SizedBox(height: small ? 8 : 24),
      if (compact || place != null || set == null)
        readAt(5, open)
      else
        for (var i = 0; i < row.sets.length; i++) readAt(5 + i / 100, i == at ? open : other(i)),
      readAt(6, ruled(const SizedBox(width: double.infinity))),
    ];
  }

  Widget _numbers(BuildContext context, {required bool compact, required bool small, required bool side}) {
    final set = _set!;
    final fields = _fields;
    final unweighed = _noWeight && fields.contains(Field.weight);
    final shown = [
      for (final field in fields)
        if (!(unweighed && field == Field.weight)) field,
    ];
    Widget number(Field field, {bool column = false}) =>
        readAt(4.0 + fields.indexOf(field) / 10, _number(context, field, small: small, side: side, column: column));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (unweighed) readAt(4, _noWeightYet(context, small: small, side: side)),
        if (compact)
          for (final field in shown) number(field)
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [for (final field in shown) Expanded(child: number(field, column: true))],
            ),
          ),
        if (editing && set.doneAtMs != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
            child: Text(
              'You did this set. Change it, then Save.',
              style: AppType.text.copyWith(color: context.colors.dim),
            ),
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
  Widget _number(BuildContext context, Field field, {required bool small, required bool side, bool column = false}) {
    final set = _set!;
    final exercise = row.exercise;
    final amount = Amount(exercise, field);
    final value = amount.of(set.values);
    final text = value == null ? '–' : amount.text(value);
    final unit = unitOf(exercise, field);
    final large = _large(context);
    final size = large ? AppType.number(text.length, large: true).fontSize! : (small ? 56.0 : 64.0);
    final style = AppType.number(1).copyWith(fontSize: size, height: 1.15, letterSpacing: size * -0.04);
    final says = '${value == null ? 'No' : text} ${spokenUnit(exercise, field)}'.trim();
    final before = set.previous == null ? null : amount.of(set.previous!);
    final was = before == null ? null : 'was ${amount.text(before)}';
    final about = unit.isEmpty
        ? null
        : Padding(
            padding: EdgeInsets.only(bottom: size * 0.16),
            child: Text(unit, style: AppType.say.copyWith(color: context.colors.dim)),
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
          constraints: const BoxConstraints(minHeight: 56),
          // Large words put the unit under the number where it does not fit beside it.
          child: large
              ? Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.end, children: [Headline(text, style), ?about])
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  spacing: 6,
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
    if (column) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          label,
          const SizedBox(height: 4),
          Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: [button(-1), button(1)]),
        ],
      );
    }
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
          : Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(child: label),
                  const SizedBox(width: 8),
                  button(-1),
                  const SizedBox(width: 8),
                  button(1),
                ],
              ),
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

  Widget _textActions(BuildContext context) {
    final set = _set;
    final open = set != null && set.doneAtMs == null;
    final swappable = row.sets.isEmpty || row.sets.any((s) => s.doneAtMs == null);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 24,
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
