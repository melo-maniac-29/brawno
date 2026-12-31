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
  const RestPage(this.actions, {super.key, required this.rest, required this.left});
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
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(name.isEmpty ? 'Next' : 'Next, ${name.toLowerCase()}', style: dim),
            if (line.isNotEmpty) Headline(line, AppType.next),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Next', style: dim),
          Headline(listName(row.exercise), AppType.next),
          const SizedBox(height: 4),
          Text([name, line].where((part) => part.isNotEmpty).join(', '), style: AppType.text.copyWith(fontSize: 18)),
        ],
      );
    }

    final record = done == null || doneAt < 0 ? null : recordText(done.exercise, done.sets[doneAt]);
    final size = MediaQuery.sizeOf(context);
    final side = size.width > size.height;
    final header = WorkoutHeader(
      actions,
      // The set this rest follows, also after the app was closed.
      undo: true,
      right: done == null ? null : placeButton(actions, workout, next?.$1 ?? done),
    );
    final time = readAt(
      1,
      Semantics(
        container: true,
        header: true,
        label: 'Rest, ${spokenTime(shown)}',
        excludeSemantics: true,
        child: Column(
          children: [
            Text('Rest', style: dim),
            Headline(formatClock(shown), AppType.time),
          ],
        ),
      ),
    );
    final then = [
      readAt(2, what()),
      if (or != null) readAt(3, _instead(or)),
      readAt(3, TogetherOnRest(actions.together)),
    ];
    final did = [
      if (record != null) Semantics(liveRegion: true, child: Text(record, style: AppType.weight(600, 16))),
      if (done != null && doneAt >= 0) readAt(4, _youDid(context, done, doneAt)),
    ];
    final buttons = Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.5,
        // Large words stand one above the other, each across the page.
        child: Flex(
          direction: isBigText(context) ? Axis.vertical : Axis.horizontal,
          crossAxisAlignment: isBigText(context) ? CrossAxisAlignment.stretch : CrossAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              flex: isBigText(context) ? 0 : 1,
              fit: FlexFit.tight,
              child: readAt(
                1,
                BigButton('+30 seconds', actions.moreRest, kind: BigKind.second, says: '30 seconds more rest'),
              ),
            ),
            Flexible(
              flex: isBigText(context) ? 0 : 1,
              fit: FlexFit.tight,
              child: readAt(2, BigButton('Skip rest', actions.goNow, kind: BigKind.pale)),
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
    final apart = !side && MediaQuery.textScalerOf(context).scale(100) <= 130;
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
                      Expanded(child: readAt(1, scroll([const SizedBox(height: 8), time]))),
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
                        child: WorkoutFrame(header: header, line: false, body: const SizedBox()),
                      ),
                      Positioned.fill(
                        child: _InSun(left: left, full: rest.fullS, shown: shown),
                      ),
                    ],
                  ),
                ),
              ),
              SafeArea(
                top: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    readAt(
                      1,
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [...then, ...did]),
                      ),
                    ),
                    readAt(2, buttons),
                  ],
                ),
              ),
            ],
          )
        // Large words need the room the scene would take.
        : WorkoutFrame(
            header: header,
            line: false,
            body: scroll([const SizedBox(height: 8), time, const SizedBox(height: 20), ...then, ...did]),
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
      padding: const EdgeInsets.only(top: 8),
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
                        Text('You did', style: AppType.text),
                        Text(words, style: AppType.weight(600, 20)),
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
            ),
        ],
      ),
    );
  }
}

/// The time left, in the middle of the sun and going down with it.
class _InSun extends StatelessWidget {
  const _InSun({required this.left, required this.full, required this.shown});
  final Duration left, shown;
  final int full;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, room) {
      final (centre, radius) = ScenePainter.sun(Time.rest, room.biggest, Sunset.part(left, full));
      return Stack(
        children: [
          Positioned.fromRect(
            rect: Rect.fromCenter(center: centre, width: radius * 1.7, height: radius * 1.1),
            child: readAt(
              1,
              Semantics(
                container: true,
                header: true,
                label: 'Rest, ${spokenTime(shown)}',
                excludeSemantics: true,
                // Night on the sun, the same in both themes.
                child: Column(
                  children: [
                    Text('Rest', style: AppType.weight(600, 16).copyWith(color: AppColors.dark.onHot)),
                    Expanded(
                      child: FittedBox(
                        child: Text(formatClock(shown), style: AppType.time.copyWith(color: AppColors.dark.onHot)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}
