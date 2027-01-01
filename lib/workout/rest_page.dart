/// The rest between two sets: the time, what comes next, and what was just done.
library;

import 'package:fit_app/library/how.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/progress/records.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/team/strip.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart' show footPadding, isBigText;
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/workout/amount.dart';
import 'package:fit_app/workout/first_feel.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/set_name.dart';
import 'package:fit_app/workout/set_page.dart';
import 'package:fit_app/workout/set_words.dart';
import 'package:fit_app/workout/workout_page.dart';
import 'package:material_ui/material_ui.dart';

/// Of [full] seconds, how much of [left] is left.
double restPart(Duration left, int full) =>
    full <= 0 ? 0 : ((left.inMilliseconds / 1000).ceil() / full).clamp(0, 1).toDouble();

/// The line that fills as the time passes; [done] of it, 0 to 1.
class TimeLine extends StatelessWidget {
  const TimeLine(this.done, {super.key});
  final double done;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      height: 6,
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(color: context.colors.line, borderRadius: BorderRadius.circular(2)),
      child: FractionallySizedBox(
        widthFactor: done,
        child: Container(
          decoration: BoxDecoration(color: context.colors.mark, borderRadius: BorderRadius.circular(2)),
        ),
      ),
    ),
  );
}

class RestPage extends StatelessWidget {
  const RestPage(this.actions, {super.key, required this.rest, required this.left, this.first = false});

  /// The very first rest of all, which says what it is.
  final bool first;
  final WorkoutActions actions;
  final Rest rest;
  final Duration left;

  @override
  Widget build(BuildContext context) {
    final workout = live.workout!;
    final c = context.colors;
    final dim = AppType.small.copyWith(color: c.dim);
    final done = workout.exercises.where((e) => e.sets.any((s) => s.id == rest.afterSet)).firstOrNull;
    final doneAt = done?.sets.indexWhere((s) => s.id == rest.afterSet) ?? -1;
    final next = live.current;
    final shown = Duration(seconds: (left.inMilliseconds / 1000).ceil());
    final or = _or(workout, done, next?.$1);

    // What comes next is the second thing the page says; on its side there is less room for it.
    final wide = MediaQuery.sizeOf(context);
    final big = wide.width > wide.height ? AppType.next : AppType.day;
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
            if (line.isNotEmpty) Headline(line, big),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Next', style: dim),
          Headline(listName(row.exercise), big),
          const SizedBox(height: 4),
          Text([name, line].where((part) => part.isNotEmpty).join(', '), style: AppType.text),
        ],
      );
    }

    final record = done == null || doneAt < 0 ? null : recordText(done.exercise, done.sets[doneAt]);
    final header = WorkoutHeader(
      actions,
      // The set this rest follows, also after the app was closed.
      undo: true,
      right: done == null ? null : placeButton(actions, workout, next?.$1 ?? done),
    );
    final size = MediaQuery.sizeOf(context);
    final side = size.width > size.height;
    final heading = readAt(
      1,
      Semantics(
        header: true,
        child: Text(
          first ? 'Now rest. The line shows how long.' : 'Rest',
          style: AppType.weight(600, 15).copyWith(color: c.dim),
        ),
      ),
    );
    final time = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        readAt(
          1,
          Semantics(
            container: true,
            label: 'Rest, ${spokenTime(shown)}',
            excludeSemantics: true,
            // Already huge: on a short phone large words leave it be, so that the next set is in sight.
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: size.height < 600 ? 1 : 2,
              child: Headline(formatClock(shown), AppType.time),
            ),
          ),
        ),
        const SizedBox(height: 20),
        TimeLine(1 - restPart(left, rest.fullS)),
        const SizedBox(height: 10),
        ExcludeSemantics(
          child: Text('of ${formatClock(Duration(seconds: rest.fullS))}', style: dim),
        ),
      ],
    );
    Widget ruled(Widget child) => Container(
      width: double.infinity,
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.line)),
      ),
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: child,
    );
    final then = [
      ruled(readAt(2, what())),
      if (done != null && done.askFeel) readAt(2, FirstFeel(done)),
      if (or != null) readAt(3, _instead(or)),
      readAt(3, TogetherOnRest(actions.together)),
    ];
    // The correction comes before the record, which is said again on the set and the done page.
    final did = [
      if (done != null && doneAt >= 0) ruled(readAt(4, _youDid(context, done, doneAt))),
      if (record != null) Semantics(liveRegion: true, child: Text(record, style: AppType.weight(600, 16))),
    ];
    final stacked = isBigText(context) || size.width < 340;
    final buttons = Padding(
      padding: footPadding,
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.5,
        // Large words and the narrowest phones: one above the other, each across the page.
        child: Flex(
          direction: stacked ? Axis.vertical : Axis.horizontal,
          crossAxisAlignment: stacked ? CrossAxisAlignment.stretch : CrossAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              flex: stacked ? 0 : 1,
              fit: FlexFit.tight,
              child: readAt(
                1,
                BigButton('+30 seconds', actions.moreRest, kind: BigKind.second, says: '30 seconds more rest'),
              ),
            ),
            if (!stacked) const SizedBox(width: 12) else const SizedBox(height: 8),
            Flexible(
              flex: stacked ? 0 : 1,
              fit: FlexFit.tight,
              child: readAt(2, BigButton('Skip rest', actions.goNow, kind: BigKind.second)),
            ),
          ],
        ),
      ),
    );
    Widget scroll(List<Widget> children) => SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Rise(
        duration: motion(context, 320),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      ),
    );
    // With little height or large words, what was done scrolls with what comes next.
    return side
        // Two halves: the time on the left, what comes and what was done on the right.
        ? SafeArea(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      readAt(3, header),
                      Expanded(child: readAt(1, scroll([heading, const SizedBox(height: 8), time]))),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: readAt(
                          1,
                          scroll([const SizedBox(height: 40), ...then, const SizedBox(height: 16), ...did]),
                        ),
                      ),
                      readAt(2, buttons),
                    ],
                  ),
                ),
              ],
            ),
          )
        // The clock at the top, what comes next on the buttons: nothing floats in the middle.
        : WorkoutFrame(
            header: header,
            line: false,
            body: LayoutBuilder(
              builder: (context, room) => SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: room.maxHeight),
                  child: Rise(
                    duration: motion(context, 320),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [const SizedBox(height: 16), heading, const SizedBox(height: 8), time],
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [const SizedBox(height: 32), ...then, ...did],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            foot: buttons,
          );
  }

  Widget _instead(WorkoutExercise or) => MergeSemantics(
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
                children: [TextSpan(text: listName(or.exercise), style: AppType.weight(600, 16))],
              ),
              style: AppType.text,
            ),
          ),
        ),
      ),
    ),
  );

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
      Field.reps => '${value ?? 0} ${isOneSided(exercise.id) ? 'times each side' : 'times'}',
      _ => '${value == null ? '–' : amount.text(value)} ${unitOf(exercise, field).replaceAll('\n', ' ')}'.trim(),
    };
    Widget step(int by) => StepButton(
      by < 0 ? Glyphs.minus : Glyphs.plus,
      '${by > 0
          ? 'More'
          : field == Field.reps
          ? 'Fewer'
          : 'Less'} ${changes(exercise, field)}',
      () => actions.step(row, at, field, by),
    );
    final name = Text('You did', style: AppType.list);
    final number = MergeSemantics(
      child: Semantics(
        button: true,
        label: 'You did $words, change the ${changes(exercise, typed)}',
        excludeSemantics: true,
        onTap: () => actions.type(row, at, typed),
        child: InkWell(
          onTap: () => actions.type(row, at, typed),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 84),
            child: Center(widthFactor: 1, heightFactor: 1, child: Text(words, style: AppType.list)),
          ),
        ),
      ),
    );
    final steps = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        step(-1),
        Flexible(child: number),
        step(1),
      ],
    );
    // With large words or long numbers the steps take a line of their own.
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      children: [name, steps],
    );
  }
}
