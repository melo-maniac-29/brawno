/// A set with a time, counted down. The app never counts the set by itself.
library;

import 'package:fit_app/workout/set_words.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/rest_page.dart';
import 'package:fit_app/workout/set_page.dart';
import 'package:fit_app/workout/workout_page.dart';
import 'package:material_ui/material_ui.dart';

class ClockPage extends StatelessWidget {
  const ClockPage(this.actions, {super.key, required this.row, required this.at, required this.hold});
  final WorkoutActions actions;
  final WorkoutExercise row;
  final int at;
  final Hold hold;

  @override
  Widget build(BuildContext context) {
    final left = live.holdLeft!;
    final over = left == Duration.zero;
    final sides = isOneSided(row.exercise.id);
    final name = headingName(live.workout!, row.exercise);
    final about = !sides ? name : '$name, ${hold.secondSide ? 'second' : 'first'} side';
    final change = sides && !hold.secondSide;
    final button = !over
        ? BigButton('Stop', actions.stopHold, kind: BigKind.level, height: 72)
        : change
        ? BigButton('Start second side', () => actions.startHold(hold.setId, secondSide: true), tall: true)
        : BigButton('Done', () => actions.doneAlready(row, at), tall: true);
    final page = WorkoutFrame(
      header: WorkoutHeader(actions, undo: false, right: placeButton(actions, live.workout!, row)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            readAt(1, Text(over ? '$about done' : about, style: AppType.say.copyWith(fontSize: 18))),
            const SizedBox(height: 4),
            readAt(
              2,
              over
                  ? Semantics(
                      liveRegion: true,
                      child: Headline(change ? 'Change sides' : 'Time is up', AppType.day, header: true),
                    )
                  : Headline(formatClock(Duration(seconds: (left.inMilliseconds / 1000).ceil())), AppType.time),
            ),
          ],
        ),
      ),
      foot: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (over)
            Center(
              child: readAt(2, QuietAction('Again', () => actions.startHold(hold.setId, secondSide: hold.secondSide))),
            ),
          Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 12), child: readAt(1, button)),
        ],
      ),
    );
    if (over) return page;
    // Dusk without the sun: the words of this page are pale.
    return Clocked(child: page);
  }
}
