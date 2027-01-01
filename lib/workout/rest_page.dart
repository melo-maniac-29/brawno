/// The rest between two sets: the time, what comes next, and what was just done.
library;

import 'package:fit_app/library/how.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/progress/records.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/team/strip.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart' show isBigText;
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/scene.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/workout/amount.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/set_name.dart';
import 'package:fit_app/workout/set_page.dart';
import 'package:fit_app/workout/set_words.dart';
import 'package:fit_app/workout/workout_page.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// A page with a clock: dusk in both themes. Only the sun moves, once a second.
class Clocked extends StatelessWidget {
  const Clocked({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Theme(
    data: AppTheme.dark,
    child: Builder(
      // Dark in both themes, so the status bar's icons are light.
      builder: (context) => AnnotatedRegion(
        value: SystemUiOverlayStyle.light,
        child: Material(color: context.colors.bg, child: child),
      ),
    ),
  );
}

/// The sun of [left] of [full] seconds behind [child].
class Sunset extends StatelessWidget {
  const Sunset({super.key, required this.left, required this.full, required this.child});
  final Duration left;
  final int full;
  final Widget child;

  /// Of [full] seconds, how much is left.
  static double part(Duration left, int full) =>
      full <= 0 ? 0 : ((left.inMilliseconds / 1000).ceil() / full).clamp(0, 1).toDouble();

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: Scene(Time.rest, progress: part(left, full), child: child),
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
    // Dusk is dark, so what stands on it is pale in both themes.
    final c = AppColors.dark;
    final dim = AppType.text.copyWith(color: c.ink);
    final done = workout.exercises.where((e) => e.sets.any((s) => s.id == rest.afterSet)).firstOrNull;
    final doneAt = done?.sets.indexWhere((s) => s.id == rest.afterSet) ?? -1;
    final next = live.current;
    final shown = Duration(seconds: (left.inMilliseconds / 1000).ceil());
    final or = _or(workout, done, next?.$1);

    Widget what() {
      if (next == null) return const SizedBox();
      final (row, at) = next;
      final set = row.sets[at];
      final line = setLine(row.exercise, set.values);
      final name = setName(row.sets, at);
      if (row.id == done?.id) {
        return Column(
          children: [
            Text(name.isEmpty ? 'Next' : 'Next, ${name.toLowerCase()}', style: dim),
            if (line.isNotEmpty) Headline(line, AppType.next),
          ],
        );
      }
      return Column(
        children: [
          Text('Next', style: dim),
          Headline(listName(row.exercise), AppType.next),
          const SizedBox(height: 4),
          Text(
            [name, line].where((part) => part.isNotEmpty).join(', '),
            textAlign: TextAlign.center,
            style: AppType.text.copyWith(fontSize: 18),
          ),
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
    // The sun needs this much height to stand clear under the heading; a phone too low for it and
    // what comes next shows the time without the sun.
    final sky = MediaQuery.paddingOf(context).top + 480;
    final apart = !side && MediaQuery.textScalerOf(context).scale(100) <= 130 && size.height >= 720;
    final said = Text(
      first && apart ? 'Now rest. The sun shows how long.' : 'Rest until the sun is down',
      textAlign: TextAlign.center,
      style: AppType.weight(600, 19).copyWith(color: c.ink),
    );
    final heading = readAt(
      1,
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        // Over the sun it keeps to one line, so that it never reaches down to it.
        child: Semantics(
          header: true,
          // Large words grow it less, so that what comes next stays in sight.
          child: apart
              ? FittedBox(fit: BoxFit.scaleDown, child: said)
              : MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3, child: said),
        ),
      ),
    );
    final time = readAt(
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
    );
    final then = [
      readAt(2, what()),
      if (or != null) readAt(3, _instead(or)),
      readAt(3, TogetherOnRest(actions.together)),
    ];
    // The correction comes before the record, which is said again on the set and the done page.
    final did = [
      if (done != null && doneAt >= 0) readAt(4, _youDid(context, done, doneAt)),
      if (record != null) Semantics(liveRegion: true, child: Text(record, style: AppType.weight(600, 16))),
    ];
    final stacked = isBigText(context) || size.width < 340;
    final buttons = Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.5,
        // Large words and the narrowest phones: one above the other, each across the page.
        child: Flex(
          direction: stacked ? Axis.vertical : Axis.horizontal,
          crossAxisAlignment: stacked ? CrossAxisAlignment.stretch : CrossAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              // Wider, so that its words stay on one line.
              // shortcut: on a narrow phone equal halves, where the longer words take two lines.
              flex: stacked ? 0 : (size.width < 380 ? 2 : 3),
              fit: FlexFit.tight,
              child: readAt(
                1,
                BigButton(
                  '30 seconds more',
                  actions.moreRest,
                  kind: BigKind.second,
                  height: 58,
                  says: '30 seconds more rest',
                ),
              ),
            ),
            if (!stacked) const SizedBox(width: 10),
            Flexible(
              flex: stacked ? 0 : 2,
              fit: FlexFit.tight,
              child: readAt(2, BigButton('Skip rest', actions.goNow, kind: BigKind.pale, height: 58)),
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
    final page = side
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
        : apart
        // The sky with the time; what comes and what was done stand on the nearest hill.
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Sunset(
                  left: left,
                  full: rest.fullS,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: WorkoutFrame(
                          header: header,
                          line: false,
                          body: Align(alignment: Alignment.topCenter, child: heading),
                        ),
                      ),
                      Positioned.fill(
                        child: InSun(
                          up: Sunset.part(left, rest.fullS),
                          text: formatClock(shown),
                          label: 'Rest, ${spokenTime(shown)}',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: size.height - sky),
                child: SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Flexible(
                        child: readAt(
                          1,
                          SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [...then, ...did]),
                          ),
                        ),
                      ),
                      readAt(2, buttons),
                    ],
                  ),
                ),
              ),
            ],
          )
        // Large words and low phones need the room the scene would take.
        : WorkoutFrame(
            header: header,
            line: false,
            body: scroll([
              heading,
              const SizedBox(height: 8),
              Center(child: time),
              const SizedBox(height: 20),
              ...then,
              ...did,
            ]),
            foot: buttons,
          );
    return Clocked(child: page);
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
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        spacing: 4,
        children: [
          Expanded(
            child: MergeSemantics(
              child: Semantics(
                button: true,
                label: 'You did $words, change the ${changes(exercise, typed)}',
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
                        Text('You did', style: AppType.small.copyWith(color: AppColors.dark.dim)),
                        Text(words, style: AppType.text.copyWith(color: AppColors.dark.dim)),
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
              '${by > 0
                  ? 'More'
                  : field == Field.reps
                  ? 'Fewer'
                  : 'Less'} ${changes(exercise, field)}',
              () => actions.step(row, at, field, by),
              onLevel: true,
            ),
        ],
      ),
    );
  }
}

/// The time left, in the middle of the sun and going down with it.
/// [text] on the sun of a [Scene] at rest colours, which stands at [up] of its way, 1 the highest.
class InSun extends StatelessWidget {
  const InSun({super.key, required this.up, required this.text, required this.label});
  final double up;
  final String text, label;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, room) {
      final (centre, radius) = ScenePainter.sun(Time.rest, room.biggest, up);
      return Stack(
        children: [
          Positioned.fromRect(
            // The digits ride up in the sun as it goes down, so no hill comes behind them.
            rect: Rect.fromCenter(
              center: centre.translate(0, -radius * 0.25 * (1 - up)),
              width: radius * 1.7,
              height: radius * 0.8,
            ),
            child: readAt(
              1,
              Semantics(
                container: true,
                label: label,
                excludeSemantics: true,
                // Night on the sun, the same in both themes.
                child: FittedBox(
                  child: Text(text, style: AppType.time.copyWith(color: AppColors.dark.onHot)),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}
