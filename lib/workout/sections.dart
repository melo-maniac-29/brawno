/// Warm up, workout and stretch: how the three parts of a session are written.
library;

import 'package:fit_app/app.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

String sectionName(Section section) => switch (section) {
  Section.warmUp => 'Warm-up',
  Section.workout => 'Workout',
  Section.stretch => 'Stretch',
};

/// The sets a person is told a number of: those of the workout part that are not warm-up sets.
Iterable<WorkoutSet> workingSets(Workout workout) => [
  for (final e in workout.exercises)
    if (e.section == Section.workout) ...e.sets.where((s) => s.setType != SetType.warmUp),
];

/// "30 s", "5 min", "1:30".
String shortTime(int seconds) => seconds < 60
    ? '$seconds s'
    : seconds % 60 == 0
    ? '${seconds ~/ 60} min'
    : formatSeconds(seconds);

String _distance(Exercise e, int metres) {
  final miles = settings.value.miles, short = isLoadedCarry(e);
  return '${formatDistance(metres, miles: miles, short: short)} ${distanceUnit(miles: miles, short: short)}';
}

/// What a warm-up or a stretch asks: "5 min", "30 s, each side", "2 × 10 reps".
String aroundText(Exercise e, List<PlannedSet> sets) {
  final each = {
    for (final s in sets)
      if (s.target.durationS case final held?)
        shortTime(held)
      else if (s.target.reps case final reps?)
        plural(reps, 'time')
      else if (s.target.distanceM case final metres?)
        _distance(e, metres)
      else
        '',
  };
  final amount = each.length == 1 && each.single.isNotEmpty
      ? '${sets.length > 1 ? '${sets.length} × ' : ''}${each.single}'
      : plural(sets.length, 'set');
  return isOneSided(e.id) ? '$amount, each side' : amount;
}

/// A quiet heading over one part.
class SectionHead extends StatelessWidget {
  const SectionHead(this.text, {super.key, this.action});
  final String text;

  /// At the end of the line; under it when the words are large.
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 16, 12, 0),
    child: SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Align(
              widthFactor: 1,
              heightFactor: 1,
              alignment: Alignment.centerLeft,
              child: Semantics(
                header: true,
                child: Text(text, style: Theme.of(context).textTheme.titleSmall!.copyWith(color: context.colors.dim)),
              ),
            ),
          ),
          ?action,
        ],
      ),
    ),
  );
}

/// [items] as rows, with a heading where another part starts. None where all of it is the workout,
/// which is how every routine looked before there were parts.
List<Widget> inSections<T>(Iterable<T> items, Section Function(T) sectionOf, Widget? Function(T) row) {
  final parts = items.any((i) => sectionOf(i) != Section.workout);
  Section? last;
  return [
    for (final item in items) ...[
      if (parts && sectionOf(item) != last) SectionHead(sectionName(last = sectionOf(item))),
      ?row(item),
    ],
  ];
}
