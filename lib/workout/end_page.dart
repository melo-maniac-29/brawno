/// The two ends of a workout: all of it done, and nothing in it yet.
library;

import 'dart:async';

import 'package:fit_app/workout/sections.dart';
import 'package:fit_app/library/how.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/workout/done_page.dart';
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
    this.did = const [],
  });
  final WorkoutHeader header;
  final BigButton button;
  final String title, line;
  final Widget? action;

  /// What stays undone today.
  final String? left;

  /// A row for each exercise with a set done.
  final List<Widget> did;

  /// What is to be chosen before the button, at the foot of the room above it.
  final Widget? choice;

  @override
  Widget build(BuildContext context) {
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
                    name,
                    const SizedBox(height: 20),
                    readAt(2, Text(line, style: AppType.say)),
                    if (left case final left?) ...[
                      const SizedBox(height: 10),
                      readAt(2, Text(left, style: AppType.text.copyWith(color: context.colors.dim))),
                    ],
                    if (did.isNotEmpty) const SizedBox(height: 20),
                    ...did,
                  ],
                ),
              ),
              if (choice case final choice?) readAt(3, choice),
            ],
          ),
        ),
      ),
    );
    return WorkoutFrame(
      header: header,
      body: body,
      above: action == null
          ? null
          : Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Align(alignment: Alignment.centerLeft, child: readAt(2, action!)),
            ),
      foot: AtFoot(child: button),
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
    // A warm-up or a stretch alone counts what it has.
    final work = workout.exercises.where((e) => e.section == Section.workout);
    final sets = work.isEmpty ? workout.exercises.expand((e) => e.sets) : workingSets(workout);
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
      did: [
        for (final e in work.isEmpty ? workout.exercises : work)
          if ([...e.sets.where((s) => s.doneAtMs != null)] case final did when did.isNotEmpty)
            readAt(
              2,
              DoneLine(
                listName(e.exercise),
                doneSaid(e.exercise, did),
                line: true,
                label: '${listName(e.exercise)}, ${doneSaid(e.exercise, did)}',
              ),
            ),
      ],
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
          ? BigButton('Finish', () => actions.finishDone(updatePlan: _changed && _updatePlan))
          : BigButton('Add an exercise', actions.addExercises),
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
    button: BigButton('Add an exercise', actions.addExercises),
  );
}
