/// What the pages of a running workout share: what can be done, the header and reading order.
library;

import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/team/strip.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart' show footScrolls, isBigText;
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// What a tap on these pages does. The live page does it.
abstract interface class WorkoutActions {
  void back();

  /// Takes back the set just done.
  void undo();
  void notDone(int setId);

  /// The whole workout.
  void list();

  /// The others one trains with.
  void together();
  void sets(WorkoutExercise row);
  void howTo(WorkoutExercise row);
  void swap(WorkoutExercise row);
  void skipPart(Section section);

  /// The main button of the set at [at]: done, saved, or its weight or clock first.
  void done(WorkoutExercise row, int at);

  /// A time counted already, without the clock.
  void doneAlready(WorkoutExercise row, int at);
  void type(WorkoutExercise row, int at, Field field);
  void step(WorkoutExercise row, int at, Field field, int by);
  void chooseWeight(WorkoutExercise row, int at);
  void addSet(WorkoutExercise row);
  void finish();

  /// "Finish" on All done: it saves at once, and changes the plan when asked to.
  void finishDone({required bool updatePlan});
  void addExercises();
  void discard();
  void moreRest();
  void goNow();

  /// Goes to another exercise while the rest runs on.
  void goTo(WorkoutExercise row);

  /// The rest page instead of the line under the header.
  void showRest();
  void stopHold();

  /// Ends a hold early: the set is done with the time that has really passed.
  void enough(WorkoutExercise row, int at);
  void startHold(int setId, {bool secondSide});
}

/// A part of the page that is read at this place, whatever stands above it.
Widget readAt(double order, Widget child) =>
    Semantics(container: true, explicitChildNodes: true, sortKey: OrdinalSortKey(order), child: child);

/// The way back, "Undo", and at the right where one is in the workout.
class WorkoutHeader extends StatelessWidget {
  const WorkoutHeader(this.actions, {super.key, required this.undo, required this.right, this.short = false});
  final WorkoutActions actions;
  final bool undo, short;

  /// The words at the right, or nothing.
  final Widget? right;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.5,
    child: ConstrainedBox(
      constraints: BoxConstraints(minHeight: short ? 48 : 56),
      child: Padding(
        padding: const EdgeInsets.only(left: 12, right: 24),
        child: Row(
          children: [
            // Read last: back, after Undo and the place in the workout.
            readAt(
              3,
              Semantics(
                container: true,
                button: true,
                label: 'Back to Today',
                onTap: actions.back,
                excludeSemantics: true,
                child: InkWell(
                  onTap: actions.back,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 6,
                        children: [
                          Glyph(Glyphs.down, size: 20, color: context.colors.ink),
                          // Beside "Undo" on a narrow phone or with large words, the arrow says it.
                          if (!undo || !(isBigText(context) || MediaQuery.sizeOf(context).width < 360))
                            Text('Today', style: AppType.weight(600, 15)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (undo) readAt(1, QuietAction('Undo', actions.undo, glyph: Glyphs.undo)),
            const SizedBox(width: 8),
            Expanded(
              child: Align(alignment: Alignment.centerRight, child: right == null ? null : readAt(2, right!)),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The header, the team's line, what scrolls between, and what stays at the foot. A screen reader
/// reads the middle, then the foot, then the header.
class WorkoutFrame extends StatelessWidget {
  const WorkoutFrame({super.key, required this.header, required this.body, this.foot, this.above, this.line = true});

  /// What stays in sight over the foot.
  final Widget? above;
  final WorkoutHeader header;
  final Widget body;
  final Widget? foot;

  /// Whether the line about those one trains with stands under the header.
  final bool line;

  @override
  Widget build(BuildContext context) => SafeArea(
    // The band at the foot reaches the bottom of the screen; anything else keeps clear of the phone's bar.
    bottom: false,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        readAt(3, header),
        if (line) TeamStrip(header.actions.together),
        Expanded(child: readAt(1, body)),
        if (above case final above?)
          readAt(
            1.5,
            // Where the page scrolls under it, a hairline says where the page ends.
            footScrolls(context)
                ? DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: context.colors.line)),
                    ),
                    child: above,
                  )
                : above,
          ),
        if (foot case final foot?) readAt(2, foot is Band || foot is AtFoot ? foot : SafeArea(top: false, child: foot)),
        if (foot == null) SizedBox(height: MediaQuery.paddingOf(context).bottom),
      ],
    ),
  );
}
