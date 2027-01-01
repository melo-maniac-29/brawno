/// A set with a time, counted down while the sun rises. The app never counts the set by itself.
library;

import 'package:fit_app/library/how.dart';
import 'package:fit_app/library/model_view.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/team/strip.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart' show isBigText;
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/scene.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/rest_page.dart';
import 'package:fit_app/workout/set_name.dart';
import 'package:fit_app/workout/set_page.dart';
import 'package:fit_app/workout/set_words.dart';
import 'package:fit_app/workout/workout_page.dart';
import 'package:material_ui/material_ui.dart';

/// Under this many seconds, a tap on Start was a slip of the finger: there is nothing to keep yet.
const _slip = 5;

class ClockPage extends StatelessWidget {
  const ClockPage(
    this.actions, {
    super.key,
    required this.row,
    required this.at,
    required this.secondSide,
    required this.left,
    required this.fullS,
  });
  final WorkoutActions actions;
  final WorkoutExercise row;
  final int at;
  final bool secondSide;

  /// Nothing left also where the first of two sides was ended early.
  final Duration left;
  final int fullS;

  int get _setId => row.sets[at].id.toInt();

  /// What follows this time, said before it is over.
  String _next() {
    if (isOneSided(row.exercise.id) && !secondSide) return 'Next, the second side.';
    // shortcut: the order as listed; two exercises taken in turn are not foreseen.
    final open = [
      for (final e in live.workout!.exercises)
        if (!e.skipped)
          for (final (i, set) in e.sets.indexed)
            if (set.doneAtMs == null) (e, i, set.id.toInt()),
    ];
    if (open.length < 2) return 'This is the last one.';
    final (other, i, _) = open[(open.indexWhere((s) => s.$3 == _setId) + 1) % open.length];
    if (other.id != row.id) return 'Next, ${listName(other.exercise)}.';
    final name = setName(other.sets, i);
    return name.isEmpty ? 'Next, one more.' : 'Next, ${name.toLowerCase()}.';
  }

  @override
  Widget build(BuildContext context) {
    final shown = Duration(seconds: (left.inMilliseconds / 1000).ceil());
    final over = left == Duration.zero;
    final sides = isOneSided(row.exercise.id);
    final name = headingName(live.workout!, row.exercise);
    final about = !sides ? name : '$name, ${secondSide ? 'second' : 'first'} side';
    final change = sides && !secondSide;
    // Dusk is dark, so what stands on it is pale in both themes.
    final c = AppColors.dark;
    final size = MediaQuery.sizeOf(context);
    final large = isBigText(context);
    // As at a rest: with little height or large words the time stands without the sun.
    final apart = size.width <= size.height && MediaQuery.textScalerOf(context).scale(100) <= 130 && size.height >= 720;

    final header = WorkoutHeader(actions, undo: false, right: placeButton(actions, live.workout!, row));
    final title = readAt(
      1,
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Semantics(
          header: true,
          child: Text(
            over ? '$about done' : about,
            textAlign: TextAlign.center,
            maxLines: apart ? 1 : null,
            overflow: apart ? TextOverflow.ellipsis : null,
            style: AppType.weight(600, 19).copyWith(color: c.ink),
          ),
        ),
      ),
    );
    final ended = change ? 'Change sides' : 'Time is up';
    final said = over ? ended : formatClock(shown);

    final note = row.notes.trim();
    final line = note.isNotEmpty ? note : howText(row.exercise)?.split(RegExp(r'(?<=\.) ')).first;
    final what = readAt(
      3,
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
        child: Row(
          spacing: 16,
          children: [
            if (!large && hasClip(row.exercise.clipId))
              SetPicture(row.exercise, key: ValueKey(row.exercise.id), height: 132),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  if (line != null)
                    Text(
                      line,
                      maxLines: apart ? 3 : null,
                      overflow: apart ? TextOverflow.ellipsis : null,
                      style: AppType.text.copyWith(color: c.ink),
                    ),
                  Text(_next(), style: AppType.text.copyWith(color: c.dim)),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    final slip = fullS - shown.inSeconds < _slip;
    final button = !over
        ? slip
              ? BigButton('Stop', actions.stopHold, kind: BigKind.level, height: 72)
              : BigButton('That is enough', () => actions.enough(row, at), tall: true)
        : change
        ? BigButton('Start second side', () => actions.startHold(_setId, secondSide: true), tall: true)
        : BigButton('Done', () => actions.doneAlready(row, at), tall: true);
    final quiet = over
        ? QuietAction('Again', () => actions.startHold(_setId, secondSide: secondSide))
        : slip
        ? null
        : QuietAction('Start over', actions.stopHold);
    final foot = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (quiet != null) Center(child: readAt(2, quiet)),
        Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 12), child: readAt(1, button)),
      ],
    );
    // The sun comes up as the time runs; at a rest it goes down. It stops short of the top, so that
    // it never reaches the name on a low phone.
    final up = 0.8 * (1 - Sunset.part(left, fullS));

    return Clocked(
      child: apart
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: RepaintBoundary(
                    child: Scene(
                      Time.rest,
                      progress: up,
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: WorkoutFrame(
                              header: header,
                              line: false,
                              body: Align(alignment: Alignment.topCenter, child: title),
                            ),
                          ),
                          Positioned.fill(
                            child: Semantics(
                              liveRegion: over,
                              child: InSun(up: up, text: said, label: said),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [TeamStrip(actions.together), what, foot],
                  ),
                ),
              ],
            )
          : WorkoutFrame(
              header: header,
              body: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    title,
                    readAt(
                      2,
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                        // Huge already: on a short phone large words leave it be, so that it is whole.
                        child: MediaQuery.withClampedTextScaling(
                          maxScaleFactor: size.height < 600 ? 1 : 2,
                          child: over
                              ? Semantics(liveRegion: true, child: Headline(ended, AppType.day, header: true))
                              : Center(child: Headline(said, AppType.time)),
                        ),
                      ),
                    ),
                    what,
                  ],
                ),
              ),
              foot: foot,
            ),
    );
  }
}
