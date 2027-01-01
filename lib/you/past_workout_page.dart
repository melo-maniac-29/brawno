import 'dart:async';

import 'package:fit_app/library/how.dart';
import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/progress/history_page.dart';
import 'package:fit_app/progress/records.dart';
import 'package:fit_app/progress/source.dart';
import 'package:fit_app/share/load.dart';
import 'package:fit_app/share/share_page.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/team/beside.dart';
import 'package:fit_app/team/company.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/rows.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/open_workout.dart';
import 'package:fit_app/workout/sections.dart';
import 'package:fit_app/you/workout_edit_page.dart';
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

/// The workout first, then what was done to warm up and to stretch.
const inOrder = [Section.workout, Section.warmUp, Section.stretch];

/// One finished workout.
typedef _Data = ({Workout workout, Map<int, int> rests});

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
      body: 'It also goes from your numbers and graphs.',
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
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Loader(
        header: const PageHead(),
        // A deleted workout is gone; do not look for it while leaving.
        load: () => _deleted ? Completer<_Data>().future : _load(),
        builder: (context, data) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const PageHead(),
            Expanded(
              child: ListView(padding: const EdgeInsets.only(bottom: 24), children: _details(context, data)),
            ),
            if (widget.source.own)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: BigButton('Do it again', () => openWorkout(context, again: widget.id)),
              ),
          ],
        ),
      ),
    ),
  );

  /// The workout, and the rest really taken under each exercise done often enough to say one.
  Future<_Data> _load() async {
    final workout = await widget.source.workout(widget.id);
    final rests = <int, int>{};
    if (widget.source.own) {
      final of = {for (final r in await store.restsOf(workoutId: widget.id)) r.workoutExerciseId: r.seconds};
      for (final row in workout.exercises) {
        final seconds = of[row.id];
        if (seconds != null && await store.restTaken(exerciseId: row.exercise.id) != null) {
          rests[row.id.toInt()] = seconds.toInt();
        }
      }
    }
    return (workout: workout, rests: rests);
  }

  List<Widget> _details(BuildContext context, _Data data) {
    final (:workout, :rests) = data;
    final dim = AppType.text.copyWith(color: context.colors.dim);
    final now = widget.now();
    final ended = workout.endedMs ?? workout.startedMs;
    // A warm-up or a stretch alone has no sets to speak of.
    final sets = workout.exercises
        .where((e) => e.section == Section.workout)
        .fold(0, (total, e) => total + e.sets.length);
    Widget line(Widget child, [double above = 0]) =>
        Padding(padding: EdgeInsets.fromLTRB(24, above, 24, 0), child: child);

    return [
      PageTitle(workout.name),
      // Who I trained with is kept for my own workouts only.
      if (widget.source.own) TrainedWith(widget.id, padding: const EdgeInsets.fromLTRB(24, 0, 24, 8)),
      line(
        Text(
          '${timeBetween(workout.startedMs, ended)}${sets == 0 ? '' : ', ${plural(sets, 'set')}'}',
          style: AppType.say,
        ),
      ),
      line(
        Text(
          '${fullDay(dayOf(workout.startedMs), now)}, '
          '${timeOfDayText(workout.startedMs)} to ${timeOfDayText(ended)}',
          style: dim,
        ),
      ),
      NewRecords(workout),
      if (workout.notes.isNotEmpty) line(Text('“${workout.notes}”', style: AppType.text), 16),
      const SizedBox(height: 8),
      for (final part in inOrder) ...[
        if (part != Section.workout && workout.exercises.any((e) => e.section == part)) SectionHead(sectionName(part)),
        for (final e in workout.exercises)
          if (e.section == part) _exercise(context, e, rests[e.id.toInt()]),
      ],
      if (widget.source.own) ...[
        line(
          Wrap(
            spacing: 32,
            children: [
              QuietAction(
                'Share a picture',
                () => openShare(context, () => sharedWorkout(widget.id), company: () => companyOf(widget.id)),
              ),
              QuietAction(
                'Fix a mistake',
                () =>
                    Navigator.of(context)
                        .push(MaterialPageRoute<void>(builder: (_) => WorkoutEditPage(workout, now: widget.now))),
              ),
            ],
          ),
          16,
        ),
        // Apart from the others, so that a slow finger does not land on it.
        line(Align(alignment: Alignment.centerLeft, child: QuietAction('Delete', _delete)), 32),
      ],
    ];
  }

  Widget _exercise(BuildContext context, WorkoutExercise row, int? rest) {
    final e = row.exercise;
    final (:work, :warmUp) = setsText(
      [for (final s in row.sets) (s.values, s.setType)],
      e.kind,
      pounds: settings.value.pounds,
      miles: settings.value.miles,
      carry: isLoadedCarry(e),
    );
    void open() => widget.source.own
        ? openExercise(context, e.id)
        : Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => ExerciseHistoryPage(e.id, now: widget.now, source: widget.source),
            ),
          );
    final between = rest == null ? '' : 'About ${formatSeconds(rest)} between sets.';
    final said = [work, warmUp, between, row.notes].where((t) => t.isNotEmpty).join('\n');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: PictureRow(
        listName(e),
        picture: IgnorePointer(child: ExerciseImage(pictureId(e), height: PictureRow.round)),
        under: said.isEmpty ? null : said,
        onTap: open,
      ),
    );
  }
}
