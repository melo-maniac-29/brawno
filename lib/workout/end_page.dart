/// The two ends of a workout: all of it done, and nothing in it yet.
library;

import 'dart:async';

import 'package:fit_app/ui/format.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/team/strip.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/scene.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/open_workout.dart';
import 'package:fit_app/workout/set_page.dart';
import 'package:fit_app/workout/workout_page.dart';
import 'package:material_ui/material_ui.dart';

class _End extends StatelessWidget {
  const _End({
    required this.header,
    required this.title,
    required this.line,
    required this.button,
    this.action,
    this.choice,
    this.left,
  });
  final WorkoutHeader header;
  final Widget button;
  final String title, line;
  final Widget? action;

  /// What stays undone today.
  final String? left;

  /// What is to be chosen before the button, at the foot of the room above it.
  final Widget? choice;

  @override
  Widget build(BuildContext context) {
    // With little height or large words there is no room for the sky.
    final sky = !isBigText(context) && MediaQuery.sizeOf(context).height >= 720;
    final name = readAt(1, Headline(title, AppType.day, header: true));
    final body = LayoutBuilder(
      builder: (context, room) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: room.maxHeight),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!sky) ...[name, const SizedBox(height: 20)],
                    readAt(2, Text(line, style: AppType.say)),
                    if (left case final left?) ...[
                      const SizedBox(height: 10),
                      readAt(2, Text(left, style: AppType.text.copyWith(color: context.colors.dim))),
                    ],
                  ],
                ),
              ),
              if (choice case final choice?) readAt(3, choice),
            ],
          ),
        ),
      ),
    );
    final foot = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), child: readAt(1, button)),
        if (action case final action?) Center(child: readAt(2, action)),
        const SizedBox(height: 12),
      ],
    );
    if (!sky) return WorkoutFrame(header: header, body: body, foot: foot);
    // The day's sky with its sun, as on Today, up to the edge of the screen.
    return UnderStatusBar(
      Skies.of(context, Time.day).sky,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Scene(
              Time.day,
              // Either sun stands whole above the words.
              space: Theme.of(context).brightness == Brightness.dark ? 132 : 76,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  readAt(3, header),
                  const SizedBox(height: 164),
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 24), child: name),
                  const SizedBox(height: 96),
                ],
              ),
            ),
            TeamStrip(header.actions.together),
            Expanded(child: readAt(1, body)),
            readAt(2, foot),
          ],
        ),
      ),
    );
  }
}

/// After the last Done. With nothing done, all that there was has been left out.
class AllDonePage extends StatefulWidget {
  const AllDonePage(this.actions, {super.key, required this.last, required this.undo});
  final WorkoutActions actions;

  /// The exercise the header names.
  final WorkoutExercise last;
  final bool undo;

  @override
  State<AllDonePage> createState() => _AllDonePageState();
}

class _AllDonePageState extends State<AllDonePage> {
  /// The workout [_changed] was last asked about.
  Workout? _asked;

  /// Whether its exercises or sets are not what was planned.
  var _changed = false;
  var _updatePlan = false;

  Future<void> _ask() async {
    final check = await live.finishCheck();
    if (mounted && check != null) setState(() => _changed = check.routineChanged);
  }

  @override
  Widget build(BuildContext context) {
    final workout = live.workout!;
    if (!identical(workout, _asked)) {
      _asked = workout;
      unawaited(_ask());
    }
    final actions = widget.actions;
    final work = workout.exercises.where((e) => e.section == Section.workout);
    final sets = (work.isEmpty ? workout.exercises : work).expand((e) => e.sets);
    final done = sets.where((s) => s.doneAtMs != null).length;
    final any = workout.exercises.any((e) => e.sets.any((s) => s.doneAtMs != null));
    final open = sets.length - done;
    // One left a while ago ended with its last set, and says so before it is saved.
    final earlier = any ? endedEarlier(live) : null;
    final minutes = (live.endsAtMs - workout.startedMs) ~/ 60000;
    final count = '${plural(done, 'set')} in ${minutes < 1 ? 1 : minutes} min';
    return _End(
      header: WorkoutHeader(actions, undo: widget.undo, right: placeButton(actions, workout, widget.last)),
      title: any ? 'All done' : 'Nothing left',
      line: !any
          ? 'You left all of it for another day.'
          : earlier == null
          ? count
          : '$count. Your last set was $earlier, so the workout ends there.',
      left: any && open > 0 ? '${plural(open, 'set')} left for another day.' : null,
      choice: any && _changed
          ? SwitchRow(
              'Do it like this next time too',
              under: 'You changed exercises or sets today.',
              value: _updatePlan,
              onChanged: (on) => setState(() => _updatePlan = on),
            )
          : null,
      button: any
          ? BigButton('Finish', () => actions.finishDone(updatePlan: _changed && _updatePlan), tall: true)
          : BigButton('Add an exercise', actions.addExercises, tall: true),
      action: any ? QuietAction('Add an exercise', actions.addExercises) : null,
    );
  }
}

class EmptyPage extends StatelessWidget {
  const EmptyPage(this.actions, {super.key});
  final WorkoutActions actions;

  @override
  Widget build(BuildContext context) => _End(
    header: WorkoutHeader(actions, undo: false, right: QuietAction('Discard', actions.discard)),
    title: 'What are you doing first?',
    line: 'Next time, your weights will be waiting.',
    button: BigButton('Add an exercise', actions.addExercises, tall: true),
  );
}
