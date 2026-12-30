/// The sets of one exercise: go to one, add one or take one out, its note, and leaving it out.
library;

import 'package:fit_app/library/how.dart';
import 'package:fit_app/progress/records.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/shapes.dart';
import 'package:fit_app/ui/sheet.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/set_words.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

enum _Do { select, add, takeOut, note, skip, bringBack, remove }

/// Shows the sets of [row] and does what was chosen.
Future<void> showSets(BuildContext context, WorkoutExercise row) async {
  final chosen = await openSheet<(_Do, int)>(context, (context) => _Sets(row));
  if (chosen == null || !context.mounted) return;
  final (what, set) = chosen;
  switch (what) {
    case _Do.select:
      await live.select(set);
    case _Do.add:
      await live.addSet(row.id);
    case _Do.takeOut:
      await takeASetOut(context, row);
    case _Do.note:
      await _writeNote(context, row);
    case _Do.skip:
      await live.skipExercise(row.id, skipped: true);
    case _Do.bringBack:
      await live.skipExercise(row.id, skipped: false);
    case _Do.remove:
      await takeExerciseOut(context, row);
  }
}

/// The last set still to do, or the last of them after asking. The only set takes its exercise with
/// it, so no exercise is left that cannot be reached.
Future<void> takeASetOut(BuildContext context, WorkoutExercise row) async {
  if (row.sets.length < 2) return takeExerciseOut(context, row);
  final open = row.sets.lastIndexWhere((s) => s.doneAtMs == null);
  if (open < 0 &&
      !await confirm(context, title: 'Take a set out?', body: 'It is done.', action: 'Take out', cancel: 'Keep it')) {
    return;
  }
  await live.removeSet(row.sets[open < 0 ? row.sets.length - 1 : open].id);
}

Future<void> takeExerciseOut(BuildContext context, WorkoutExercise row) async {
  final done = row.sets.where((s) => s.doneAtMs != null).length;
  if (done > 0 &&
      !await confirm(
        context,
        title: 'Take out ${listName(row.exercise)}?',
        body: done == 1 ? 'Its 1 done set is lost.' : 'Its $done done sets are lost.',
        action: 'Take out',
        cancel: 'Keep it',
      )) {
    return;
  }
  await live.removeExercise(row.id);
}

Future<void> _writeNote(BuildContext context, WorkoutExercise row) async {
  var typed = row.notes;
  // True to save, false to clear.
  final kept = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: const Text('Note'),
      content: TextFormField(
        initialValue: row.notes,
        autofocus: true,
        minLines: 1,
        maxLines: 4,
        textCapitalization: TextCapitalization.sentences,
        inputFormatters: [LengthLimitingTextInputFormatter(500)],
        decoration: const InputDecoration(hintText: 'Seat height, grip, how it felt'),
        onChanged: (text) => typed = text,
      ),
      actionsOverflowButtonSpacing: 8,
      actions: [
        if (row.notes.isNotEmpty || row.lastNote != null) ...[
          QuietAction('Clear', () => Navigator.pop(context, false)),
          const SizedBox(width: 16),
        ],
        QuietAction('Cancel', () => Navigator.pop(context)),
        const SizedBox(width: 16),
        QuietAction('Save', () => Navigator.pop(context, true)),
      ],
    ),
  );
  if (kept == true) await live.setNote(row.id, typed);
  if (kept == false) await live.clearNote(row.id);
}

class _Sets extends StatelessWidget {
  const _Sets(this.row);
  final WorkoutExercise row;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final small = AppType.small.copyWith(color: c.dim);
    final current = live.workout?.currentSet;
    void close(_Do what, [int set = 0]) => Navigator.pop(context, (what, set));
    Widget set(WorkoutSet s) {
      final done = s.doneAtMs != null;
      final now = s.id == current && !done;
      final kind = switch (s.setType) {
        SetType.warmUp => 'Warm-up set',
        SetType.drop => 'Drop set',
        SetType.failure => 'To the limit',
        SetType.normal => '',
      };
      final line = setLine(row.exercise, s.values);
      return SheetRow(
        onTap: () => close(_Do.select, s.id),
        child: Row(
          spacing: 14,
          children: [
            _Mark(
              done
                  ? c.hot
                  : now
                  ? c.ink
                  : c.planned,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(line.isEmpty ? 'No numbers yet' : line, style: AppType.weight(600, 16)),
                  if (kind.isNotEmpty) Text(kind, style: small),
                  if (recordText(row.exercise, s) case final record?) Text(record, style: small),
                ],
              ),
            ),
            if (done || now) Text(done ? 'done' : 'now', style: small),
          ],
        ),
      );
    }

    return SheetPage(listName(row.exercise), [
      for (final s in row.sets) set(s),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
        child: Wrap(
          spacing: 32,
          children: [
            QuietAction('Add a set', () => close(_Do.add)),
            if (row.sets.isNotEmpty) QuietAction('Take a set out', () => close(_Do.takeOut)),
          ],
        ),
      ),
      SheetRow(
        onTap: () => close(_Do.note),
        child: Row(
          spacing: 14,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Note', style: AppType.weight(650, 16)),
                  if (row.notes.isNotEmpty) Text(row.notes, style: small),
                  if (row.lastNote case final note?)
                    Text('Last note: $note', style: small)
                  else if (row.notes.isEmpty)
                    Text('Seat height, grip, how it felt', style: small),
                ],
              ),
            ),
            const Glyph(Glyphs.forward),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Wrap(
          spacing: 32,
          children: [
            if (row.skipped)
              QuietAction('Bring this exercise back', () => close(_Do.bringBack))
            else if (row.sets.any((s) => s.doneAtMs == null))
              QuietAction('Skip this exercise today', () => close(_Do.skip)),
            QuietAction('Take out the exercise', () => close(_Do.remove)),
          ],
        ),
      ),
    ]);
  }
}

class _Mark extends StatelessWidget {
  const _Mark(this.color);
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 22,
    height: 14,
    child: DecoratedBox(
      decoration: ShapeDecoration(color: color, shape: const SkewBorder()),
    ),
  );
}
