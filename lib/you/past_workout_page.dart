import 'dart:async';

import 'package:fit_app/library/wording.dart';
import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/progress/history_page.dart';
import 'package:fit_app/progress/records.dart';
import 'package:fit_app/progress/source.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/rows.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/open_workout.dart';
import 'package:fit_app/you/workout_edit_page.dart';
import 'package:fit_app/workout/sections.dart';
import 'package:material_ui/material_ui.dart';

Future<void> openPastWorkout(
  BuildContext context,
  int id, {
  DateTime Function() now = DateTime.now,
  Source source = const Source(),
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => PastWorkoutPage(id: id, now: now, source: source),
  ),
);

/// One finished workout.
class PastWorkoutPage extends StatefulWidget {
  const PastWorkoutPage({super.key, required this.id, this.now = DateTime.now, this.source = const Source()});
  final int id;
  final Source source;
  final DateTime Function() now;

  @override
  State<PastWorkoutPage> createState() => _PastWorkoutPageState();
}

class _PastWorkoutPageState extends State<PastWorkoutPage> {
  var _deleted = false;

  Future<void> _delete() async {
    final yes = await confirm(
      context,
      title: 'Delete this workout?',
      body: 'It cannot be brought back.',
      action: 'Delete',
      cancel: 'Keep it',
    );
    if (!yes || !mounted) return;
    if (!await attempt(context, () => store.deleteWorkout(id: widget.id))) return;
    _deleted = true;
    if (mounted) Navigator.pop(context);
    dataChanged.value++;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Loader(
          header: const PageTop(back: true),
          // A deleted workout is gone; do not look for it while leaving.
          load: () => _deleted ? Completer<Workout>().future : widget.source.workout(widget.id),
          builder: (context, workout) => Column(
            children: [
              PageTop(
                back: true,
                action: !widget.source.own
                    ? null
                    : SlantButton(
                        'Edit',
                        () => Navigator.of(context)
                            .push(MaterialPageRoute<void>(builder: (_) => WorkoutEditPage(workout, now: widget.now))),
                      ),
              ),
              Expanded(
                child: ListView(padding: const EdgeInsets.only(bottom: 24), children: _details(context, workout)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _details(BuildContext context, Workout workout) {
    final dim = TextStyle(color: context.colors.dim);
    final small = Theme.of(context).textTheme.bodySmall!.copyWith(color: context.colors.dim);
    final now = widget.now();
    final ended = workout.endedMs ?? workout.startedMs;
    final day = relativeDay(dayOf(workout.startedMs), now);
    final when = day == 'Today' || day == 'Yesterday' ? day.toLowerCase() : 'on $day';
    final sets = workout.exercises
        .where((e) => e.section == Section.workout)
        .fold(0, (total, e) => total + e.sets.length);
    // Pictured by what was trained.
    final work = workout.exercises.where((e) => e.section == Section.workout);
    final ids = {for (final e in work.isEmpty ? workout.exercises : work) e.exercise.id};
    final units = settings.value;

    String describe(WorkoutExercise e, WorkoutSet s) {
      final text = setText(
        e.exercise.kind,
        s.values,
        pounds: units.pounds,
        miles: units.miles,
        carry: isLoadedCarry(e.exercise),
      );
      return switch (s.setType) {
        SetType.normal => text,
        SetType.warmUp => '$text (warm-up)',
        SetType.drop => '$text (drop)',
        SetType.failure => '$text (to failure)',
      };
    }

    return [
      // A warm-up or a stretch alone has no sets to speak of.
      Say(
        '${workout.name} $when. ${sets == 0 ? '' : '${plural(sets, 'set')} in '}'
        '${timeBetween(workout.startedMs, ended)}.',
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
        child: Text('${timeOfDayText(workout.startedMs)} to ${timeOfDayText(ended)}', style: dim),
      ),
      NewRecords(workout),
      ExerciseLine(ids.take(6).toList()),
      if (workout.notes.isNotEmpty) Padding(padding: const EdgeInsets.all(24), child: Text(workout.notes)),
      ...inSections(
        workout.exercises,
        (e) => e.section,
        (e) => PictureRow(
          picture: pictureId(e.exercise),
          name: e.exercise.name,
          under: e.sets.map((s) => describe(e, s)).join(', '),
          below: e.notes.isEmpty ? null : Text(e.notes, style: small),
          onTap: () => widget.source.own
              ? openExercise(context, e.exercise.id)
              : Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ExerciseHistoryPage(e.exercise.id, now: widget.now, source: widget.source),
                  ),
                ),
        ),
      ),
      if (widget.source.own)
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 16,
            runSpacing: 8,
            children: [
              SlantButton('Do it again', () => openWorkout(context, again: widget.id)),
              SlantButton('Delete', _delete),
            ],
          ),
        ),
    ];
  }
}
