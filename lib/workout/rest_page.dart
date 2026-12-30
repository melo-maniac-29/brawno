/// The rest between two sets: the time, what comes next, and what was just done.
library;

import 'package:fit_app/library/how.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/progress/records.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/workout/amount.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/set_name.dart';
import 'package:fit_app/workout/set_page.dart';
import 'package:fit_app/workout/set_words.dart';
import 'package:fit_app/workout/workout_page.dart';
import 'package:material_ui/material_ui.dart';

/// The level behind a page with a clock: from under the header down to 180, so the buttons always
/// stand on it. It moves once a second and is still between.
class Clocked extends StatelessWidget {
  const Clocked({super.key, required this.left, required this.full, required this.child});
  final Duration left;
  final int full;
  final Widget child;

  static const _foot = 180.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, room) {
      final seconds = (left.inMilliseconds / 1000).ceil();
      final part = full <= 0 ? 0.0 : (seconds / full).clamp(0.0, 1.0);
      final top = MediaQuery.paddingOf(context).top + 56;
      final height = _foot + (room.maxHeight - top - _foot).clamp(0.0, double.infinity) * part;
      return Stack(
        fit: StackFit.expand,
        children: [
          Positioned(left: 0, right: 0, bottom: 0, child: Level(height)),
          child,
        ],
      );
    },
  );
}

class RestPage extends StatelessWidget {
  const RestPage(this.actions, {super.key, required this.rest, required this.left});
  final WorkoutActions actions;
  final Rest rest;
  final Duration left;

  @override
  Widget build(BuildContext context) {
    final workout = live.workout!;
    final c = context.colors;
    final dim = AppType.text.copyWith(color: c.dim);
    final done = workout.exercises.where((e) => e.sets.any((s) => s.id == rest.afterSet)).firstOrNull;
    final doneAt = done?.sets.indexWhere((s) => s.id == rest.afterSet) ?? -1;
    final next = live.current;
    final shown = Duration(seconds: (left.inMilliseconds / 1000).ceil());
    final or = _or(workout, done, next?.$1);
    final minutes = shown.inMinutes, seconds = shown.inSeconds % 60;
    final spoken = minutes == 0 ? '$seconds seconds' : '$minutes minute${minutes == 1 ? '' : 's'} $seconds';

    Widget what() {
      if (next == null) return const SizedBox();
      final (row, at) = next;
      final set = row.sets[at];
      final line = setLine(row.exercise, set.values);
      final name = setName(row.sets, at);
      if (row.id == done?.id) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(name.isEmpty ? 'Next' : 'Next, ${name.toLowerCase()}', style: dim),
            if (line.isNotEmpty) Lean(line, AppType.next),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Next', style: dim),
          Lean(listName(row.exercise), AppType.next),
          const SizedBox(height: 4),
          Text([name, line].where((part) => part.isNotEmpty).join(', '), style: AppType.text.copyWith(fontSize: 18)),
        ],
      );
    }

    final record = done == null || doneAt < 0 ? null : recordText(done.exercise, done.sets[doneAt]);
    return Clocked(
      left: left,
      full: rest.fullS,
      child: WorkoutFrame(
        header: WorkoutHeader(
          actions,
          // The set this rest follows, also after the app was closed.
          undo: true,
          right: done == null ? null : placeButton(actions, workout, next?.$1 ?? done),
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Rise(
            duration: motion(context, 320),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 8),
                readAt(
                  1,
                  Semantics(
                    container: true,
                    header: true,
                    label: 'Rest, $spoken',
                    excludeSemantics: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Rest', style: dim),
                        Lean(formatClock(shown), AppType.time),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                readAt(2, what()),
                if (or != null)
                  readAt(
                    3,
                    MergeSemantics(
                      child: Semantics(
                        button: true,
                        child: InkWell(
                          onTap: () => actions.goTo(or),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 48),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              heightFactor: 1,
                              child: Text.rich(
                                TextSpan(
                                  text: 'or ',
                                  children: [TextSpan(text: listName(or.exercise), style: AppType.weight(700, 16))],
                                ),
                                style: AppType.text,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        foot: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (record != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Semantics(liveRegion: true, child: Text(record, style: AppType.weight(700, 16))),
              ),
            if (done != null && doneAt >= 0) readAt(1, _youDid(context, done, doneAt)),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.5,
                child: Row(
                  children: [
                    Expanded(
                      child: readAt(
                        2,
                        BigButton('+30 s', actions.moreRest, kind: BigKind.level, says: '30 seconds more rest'),
                      ),
                    ),
                    Expanded(child: readAt(3, BigButton('Go now', actions.goNow, kind: BigKind.level))),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The exercise one can go to instead: that of the last set done if the next one is another,
  /// otherwise the next in the list with sets left.
  WorkoutExercise? _or(Workout workout, WorkoutExercise? done, WorkoutExercise? next) {
    bool left(WorkoutExercise e) =>
        e.section == Section.workout && !e.skipped && e.sets.any((s) => s.doneAtMs == null) && e.id != next?.id;
    if (done == null || next == null) return null;
    if (done.id != next.id && left(done)) return done;
    final at = workout.exercises.indexWhere((e) => e.id == next.id);
    return [...workout.exercises.skip(at + 1), ...workout.exercises.take(at)].where(left).firstOrNull;
  }

  /// The set just done, to put right: its reps, time or distance, and by a tap its weight.
  Widget _youDid(BuildContext context, WorkoutExercise row, int at) {
    final exercise = row.exercise;
    final fields = fieldsFor(exercise);
    final field = fields.where((f) => f != Field.weight).firstOrNull ?? fields.first;
    final typed = fields.first;
    final amount = Amount(exercise, field);
    final value = amount.of(row.sets[at].values);
    final words = switch (field) {
      Field.reps => '${value ?? 0} ${isOneSided(exercise.id) ? 'reps each side' : 'reps'}',
      _ => '${value == null ? '–' : amount.text(value)} ${unitOf(exercise, field).replaceAll('\n', ' ')}'.trim(),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
      child: Row(
        spacing: 4,
        children: [
          Expanded(
            child: MergeSemantics(
              child: Semantics(
                button: true,
                label: 'You did $words, change it',
                excludeSemantics: true,
                onTap: () => actions.type(row, at, typed),
                child: InkWell(
                  onTap: () => actions.type(row, at, typed),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('You did', style: AppType.text.copyWith(color: context.colors.dim)),
                        Text(words, style: AppType.weight(700, 18)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          for (final by in const [-1, 1])
            StepButton(
              by < 0 ? Glyphs.minus : Glyphs.plus,
              '${by < 0 ? 'Less' : 'More'} ${changes(exercise, field)}',
              () => actions.step(row, at, field, by),
              onLevel: true,
            ),
        ],
      ),
    );
  }
}
