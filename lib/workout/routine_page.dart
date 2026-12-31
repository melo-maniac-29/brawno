/// One saved workout: what is in it, and its start.
library;

import 'dart:async';

import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/library/how.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/plans/plan_page.dart';
import 'package:fit_app/plans/share_page.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/team/session.dart';
import 'package:fit_app/team/entry.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/workout/open_workout.dart';
import 'package:fit_app/workout/routine_editor.dart';
import 'package:fit_app/workout/sections.dart';
import 'package:material_ui/material_ui.dart';

typedef _Data = ({Routine routine, Workout? active, Map<String, Exercise> exercises, Map<String, Values> last});

class RoutinePage extends StatefulWidget {
  const RoutinePage(this.id, {super.key});
  final int id;

  @override
  State<RoutinePage> createState() => _RoutinePageState();
}

class _RoutinePageState extends State<RoutinePage> {
  var _reload = 0;
  var _busy = false;
  var _deleted = false;

  /// The warm-up and the stretch that have been opened.
  final _open = <Section>{};

  Future<_Data> _load() async {
    final routine = (await store.routines()).where((r) => r.id == widget.id).firstOrNull;
    if (routine == null) throw StateError('That workout does not exist');
    final exercises = await exercisesById([for (final e in routine.exercises) e.exerciseId]);
    final last = <String, Values>{};
    for (final id in exercises.keys) {
      if (await store.lastWorkingSet(exerciseId: id) case final set?) last[id] = set;
    }
    return (routine: routine, active: await store.activeWorkout(), exercises: exercises, last: last);
  }

  Future<void> _copy() async {
    if (_busy) return;
    _busy = true;
    var copy = 0;
    final made = await attempt(context, () async => copy = await store.duplicateRoutine(id: widget.id));
    _busy = false;
    if (!made || !mounted) return;
    Navigator.pushReplacement(context, MaterialPageRoute<void>(builder: (_) => RoutinePage(copy)));
    dataChanged.value++;
  }

  Future<void> _delete(Routine routine) async {
    var plans = <Week>[];
    if (!await attempt(context, () async => plans = await store.weeks()) || !mounted) return;
    final yes = await confirm(
      context,
      title: 'Delete ${routine.name}?',
      body: _whatGoes(routine.id, plans),
      action: 'Delete',
    );
    if (!yes || !mounted) return;
    if (!await attempt(context, () => store.deleteRoutine(id: routine.id))) return;
    _deleted = true;
    if (mounted) Navigator.pop(context);
    dataChanged.value++;
  }

  /// What deleting the workout [id] does: the days of [plans] that have it, and what they become.
  static String _whatGoes(int id, List<Week> plans) {
    final on = <String>[];
    var count = 0;
    for (final plan in plans) {
      final days = [
        for (var i = 0; i < 7; i++)
          if (plan.days[i] == id) '${weekdayNames[i]}s',
      ];
      if (days.isEmpty) continue;
      count += days.length;
      on.add('on ${_and(days)} in “${plan.name}”');
    }
    const past = 'Your past workouts stay.';
    if (count == 0) return past;
    final after = count == 1 ? 'That day becomes a rest day.' : 'Those days become rest days.';
    return 'It is ${_and(on)}. $after $past';
  }

  /// "a, b and c".
  static String _and(List<String> all) =>
      all.length < 2 ? all.join() : '${all.sublist(0, all.length - 1).join(', ')} and ${all.last}';

  Future<void> _start(Workout? active) async {
    await openWorkout(context, routineId: active == null ? widget.id : null);
    if (mounted) setState(() => _reload++);
  }

  @override
  Widget build(BuildContext context) => Loader(
    of: _reload,
    header: const SafeArea(child: PageHead()),
    load: () => _deleted ? Completer<_Data>().future : _load(),
    builder: (context, data) => SubPage(
      top: PageHead(
        action: QuietAction(
          'Change',
          () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => RoutineEditor(id: widget.id))),
        ),
      ),
      foot: BigButton(
        data.active == null ? 'Start' : 'Continue',
        () => _start(data.active),
        says: data.active == null ? 'Start ${data.routine.name}' : 'Continue ${data.active!.name}',
      ),
      child: _body(context, data),
    ),
  );

  /// "Warm-up, 7 exercises, stretch".
  static String _holds(Routine routine) {
    bool has(Section section) => routine.exercises.any((e) => e.section == section);
    final work = routine.exercises.where((e) => e.section == Section.workout).length;
    final parts = [
      if (has(Section.warmUp)) 'warm-up',
      if (work > 0) plural(work, 'exercise'),
      if (has(Section.stretch)) 'stretch',
    ].join(', ');
    return parts.isEmpty ? 'No exercises' : capitalised(parts);
  }

  Widget _body(BuildContext context, _Data data) {
    final routine = data.routine;
    final dim = AppType.text.copyWith(color: context.colors.dim);
    List<Widget> rows(Section section) => [
      for (final entry in routine.exercises)
        if (entry.section == section) _exercise(context, entry, data),
    ];
    final work = rows(Section.workout);
    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 4, 24, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Headline(routine.name, AppType.question, header: true),
              const SizedBox(height: 12),
              Text(_holds(routine), style: dim),
              if (routine.exercises.isNotEmpty)
                Text('About ${routineMinutes(routine, data.exercises)} min', style: dim),
            ],
          ),
        ),
        ...work,
        for (final section in const [Section.warmUp, Section.stretch])
          if (rows(section) case final held when held.isNotEmpty) ...[
            _part(context, section),
            if (_open.contains(section)) ...held,
          ],
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
          child: Wrap(
            spacing: 32,
            children: [
              // Left out altogether where there is none: an empty one would still take its space.
              if (team != null && routine.exercises.isNotEmpty)
                TeamEntry(
                  quiet: true,
                  label: 'Train together',
                  routine: (name: routine.name, save: () async => widget.id),
                ),
              QuietAction(
                'Send it',
                () =>
                    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => SharePage(routineId: routine.id))),
              ),
              QuietAction('Copy', _copy),
              QuietAction('Delete', () => _delete(routine)),
            ],
          ),
        ),
      ],
    );
  }

  /// The title of the warm-up or the stretch, which opens it.
  Widget _part(BuildContext context, Section section) {
    final open = _open.contains(section);
    final name = sectionName(section);
    void toggle() => setState(() => open ? _open.remove(section) : _open.add(section));
    return Semantics(
      container: true,
      button: true,
      expanded: open,
      label: name,
      onTap: toggle,
      excludeSemantics: true,
      child: InkWell(
        onTap: toggle,
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
          alignment: Alignment.centerLeft,
          child: Row(
            children: [
              Expanded(
                child: Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
              Transform.flip(
                flipY: open,
                child: Glyph(Glyphs.down, size: 18, color: context.colors.dim),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _exercise(BuildContext context, RoutineExercise entry, _Data data) {
    final dim = context.colors.dim;
    final e = data.exercises[entry.exerciseId]!;
    final last = entry.section == Section.workout ? data.last[entry.exerciseId] : null;
    final name = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(nameAmong(e, data.exercises.values), style: AppType.list),
        if (last != null) Text('Last time ${_lastTime(e, last)}', style: AppType.small.copyWith(color: dim)),
      ],
    );
    final amount = Text(
      planAmount(e, entry),
      textAlign: isBigText(context) ? TextAlign.start : TextAlign.end,
      style: AppType.list.copyWith(color: dim),
    );
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: () => openExercise(context, e.id),
          child: Container(
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
            alignment: Alignment.centerLeft,
            child: isBigText(context)
                ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [name, amount])
                : LayoutBuilder(
                    builder: (context, size) => Row(
                      spacing: 12,
                      children: [
                        Expanded(child: name),
                        ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: size.maxWidth / 2),
                          child: amount,
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  /// The weight where there was one, otherwise what was done.
  static String _lastTime(Exercise e, Values last) {
    final pounds = settings.value.pounds;
    if (last.weightGrams case final grams? when grams > 0) {
      return '${formatWeight(grams, pounds: pounds)} ${weightUnit(pounds: pounds)}';
    }
    return setText(e.kind, last, pounds: pounds, miles: settings.value.miles, carry: isLoadedCarry(e));
  }
}
