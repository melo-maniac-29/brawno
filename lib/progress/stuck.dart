/// "What should I do next time?" and "Why am I stuck?", and the rest one really takes.
library;

import 'package:fit_app/library/exercise_page.dart';
import 'package:fit_app/progress/series.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/workout/set_words.dart';
import 'package:material_ui/material_ui.dart';

/// "Next time: 47.5 kg. You did all 10, three times." Nothing where it is not yet time.
class NextWeight extends StatelessWidget {
  const NextWeight(this.exercise, {super.key});
  final Exercise exercise;

  @override
  Widget build(BuildContext context) => Loader(
    part: true,
    load: () async => (step: await store.nextStep(exerciseId: exercise.id)),
    builder: (context, found) => found.step == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 8),
            child: Text(
              'Next time: ${valueText(Measure.weight, exercise, nextGrams(found.step!))}'
              '${exercise.kind == Kind.bodyweightAssisted ? ' of help' : ''}. '
              '${reachedWords(exercise, [for (final n in found.step!.lastReps) n.toInt()])}',
              style: AppType.weight(600, 17),
            ),
          ),
  );
}

/// An exercise that has stood still for weeks, and three things people try. Said once under its
/// hill, and gone when the numbers move.
class StuckNote extends StatelessWidget {
  const StuckNote(this.exercise, {super.key, this.now = DateTime.now});
  final Exercise exercise;
  final DateTime Function() now;

  @override
  Widget build(BuildContext context) => Loader(
    part: true,
    load: () async => (stuck: await store.stuck(exerciseId: exercise.id, nowMs: now().millisecondsSinceEpoch)),
    builder: (context, found) => found.stuck == null ? const SizedBox.shrink() : _body(context, found.stuck!),
  );

  Widget _body(BuildContext context, Stuck stuck) {
    final v = stuck.set_;
    final reps = v.reps;
    final grams = v.weightGrams;
    final seconds = v.durationS;
    final what = [
      if (grams != null && grams > 0) valueText(Measure.weight, exercise, grams),
      if (reps != null) plural(reps, 'time') else if (seconds != null) formatSeconds(seconds),
    ].join(', ');
    final step = stuck.smallerStepGrams;
    final tries = [
      if (reps != null) 'One more time in each set, before more weight.',
      if (step != null) 'A smaller step: ${weightText(step)}.',
      'Another exercise for the same muscles for a few weeks.',
    ];
    final muscle = exercise.muscles.isEmpty ? null : exercise.muscles.reduce((a, b) => b.share > a.share ? b : a).name;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text('The same for ${plural(stuck.weeks.toInt(), 'week')}.', style: AppType.weight(600, 23)),
          ),
          const SizedBox(height: 4),
          Text(
            '$what, since ${shortDay(stuck.sinceMs, now())}. '
            '${tries.length == 3 ? 'Three things' : 'Things'} people try:',
            style: AppType.text,
          ),
          for (final (i, one) in tries.indexed)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: MergeSemantics(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 12,
                  children: [
                    Text('${i + 1}', style: AppType.weight(600, 16).copyWith(color: context.colors.dim)),
                    Expanded(child: Text(one, style: AppType.text)),
                  ],
                ),
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: QuietAction(
              'Show me some',
              () =>
                  Navigator.of(context)
                      .push(MaterialPageRoute<void>(builder: (_) => _Others(muscle, without: exercise.id))),
            ),
          ),
        ],
      ),
    );
  }
}

/// The other exercises for the same main muscle.
class _Others extends StatelessWidget {
  const _Others(this.muscle, {required this.without});
  final String? muscle;
  final String without;

  Future<List<Exercise>> _load() async => [
    for (final e in await store.exercises(search: ''))
      if (e.id != without &&
          e.muscles.isNotEmpty &&
          e.muscles.reduce((a, b) => b.share > a.share ? b : a).name == muscle)
        e,
  ];

  @override
  Widget build(BuildContext context) => SubPage(
    top: const PageHead(),
    child: Loader(
      load: _load,
      builder: (context, found) => ListView.builder(
        itemCount: found.length + 1,
        itemBuilder: (context, i) => i == 0
            ? const PageTitle('For the same muscles')
            : ValueRow(found[i - 1].name, forward: true, onTap: () => openExercise(context, found[i - 1].id)),
      ),
    ),
  );
}

/// "You usually rest about 2:30. Set the clock to that?" For the page of a rest: nothing with too
/// little to go by. The pause is from one set ticked to the next, so the set is in it.
class UsualRest extends StatelessWidget {
  const UsualRest(this.exerciseId, {super.key, required this.onSet});
  final String exerciseId;
  final ValueChanged<int> onSet;

  @override
  Widget build(BuildContext context) => Loader(
    of: exerciseId,
    part: true,
    load: () async => (seconds: (await store.restTaken(exerciseId: exerciseId))?.toInt()),
    builder: (context, found) {
      final seconds = found.seconds;
      if (seconds == null) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('You usually rest about ${formatSeconds(seconds)}.', style: AppType.text),
            QuietAction('Set the clock to that', () => onSet(seconds)),
          ],
        ),
      );
    },
  );
}
