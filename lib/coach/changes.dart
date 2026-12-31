/// What a trainer changed, on the client's side: a calm row on Today and My plan, and what is new
/// beside what it was.
library;

import 'dart:async';

import 'package:fit_app/coach/coach.dart';
import 'package:fit_app/coach/my_trainer_page.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/week/week.dart';
import 'package:fit_app/workout/routine_page.dart';
import 'package:material_ui/material_ui.dart';

/// "Rahul changed Thursday"
String changeTitle(CoachChange change, String name) {
  final days = [for (final d in change.days) weekdayNames[d.day]];
  final what = days.length > 2 ? 'your plan' : days.join(' and ');
  return '$name changed $what';
}

/// "Easy day instead of rest".
String changeWords(CoachDay day) {
  if (day.old == day.new_) return '${day.new_ ?? 'Rest'}, with other exercises';
  return '${day.new_ ?? 'Rest'} instead of ${day.old ?? 'rest'}';
}

/// The changes not yet looked at, as one row: the one day, or how many. Nothing without any.
class ChangeNotes extends StatelessWidget {
  const ChangeNotes({super.key, this.side = 24, this.below = 0});

  /// The margin left and right, where the page does not have one of its own, and the room under
  /// the row.
  final double side, below;

  @override
  Widget build(BuildContext context) {
    final part = coaching;
    if (part == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: part,
      builder: (context, _) {
        final fresh = part.changes.where((c) => !c.seen && !c.asked).toList();
        if (fresh.isEmpty) return const SizedBox.shrink();
        final name = part.mine?.name ?? 'Your trainer';
        final days = fresh.fold(0, (sum, c) => sum + c.days.length);
        final one = days == 1;
        return Padding(
          padding: EdgeInsets.only(bottom: below),
          child: ValueRow(
            one ? changeTitle(fresh.single, name) : '$name changed $days days',
            under: one ? changeWords(fresh.single.days.single) : null,
            side: side,
            forward: true,
            onTap: () => one ? openChange(context, fresh.single) : _openAll(context, fresh),
          ),
        );
      },
    );
  }

  /// Several at once: they are all listed on My trainer, and count as looked at.
  Future<void> _openAll(BuildContext context, List<CoachChange> fresh) async {
    unawaited(Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const MyTrainerPage())));
    for (final change in fresh) {
      await coaching!.seen(change);
    }
  }
}

/// The workout [day] has now in the person's own plan, and how long it takes.
Future<(Routine, int)?> _workout(CoachDay day) async {
  final week = await viewOverview(today());
  final date = day.date;
  final id = date == null
      ? week.week?.days[day.day]
      : week.days.where((d) => d.date == date).firstOrNull?.routineId ??
            week.coming.where((c) => c.date == date).firstOrNull?.routineId;
  final routines = await routinesWith(week.routines);
  final routine = routines.byId[id];
  return routine == null ? null : (routine, routineMinutes(routine, routines.exercises));
}

/// When the change holds: one date, or every week. Among several days each is named.
String _when(CoachDay day, {required bool single}) {
  final date = day.date == null ? null : DateTime.parse(day.date!);
  final said = date == null ? null : '${date.day} ${monthName(date, today())}';
  if (single) return said ?? 'Every week';
  return '${weekdayNames[day.day]}${said == null ? ', every week' : ' $said'}';
}

/// What is new and what it was, with the way to ask for the old one back.
Future<void> openChange(BuildContext context, CoachChange change) async {
  final part = coaching!;
  final name = part.mine?.name ?? 'Your trainer';
  await part.seen(change);
  final workouts = <(Routine, int)?>[];
  try {
    for (final day in change.days) {
      workouts.add(await _workout(day));
    }
  } on Object {
    // Without them there is no time to say and no page to open.
  }
  if (!context.mounted) return;
  final single = change.days.length == 1;
  final routine = single ? workouts.firstOrNull?.$1 : null;
  final answer = await openSheet<String>(context, (context) {
    final dim = AppType.text.copyWith(color: context.colors.dim);
    void pick(String what) => Navigator.pop(context, what);
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetTitle(
            changeTitle(change, name),
            about: change.asked ? 'You asked for the old one back. $name decides.' : null,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, day) in change.days.indexed)
                  MergeSemantics(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_when(day, single: single), style: dim),
                          Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(text: day.new_ ?? 'Rest', style: AppType.weight(700, 20)),
                                if (i < workouts.length && workouts[i] != null)
                                  TextSpan(text: ', ${workouts[i]!.$2} min'),
                              ],
                            ),
                            style: AppType.say,
                          ),
                          Text(
                            day.old == null
                                ? 'It was a rest day.'
                                : day.old == day.new_
                                ? 'It had other exercises.'
                                : 'It was ${day.old}.',
                            style: dim,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: BigButton('OK', () => Navigator.pop(context)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Wrap(
              spacing: 32,
              children: [
                if (routine != null) QuietAction('See the workout', () => pick('see')),
                QuietAction(
                  change.asked ? 'Do not ask for it back' : 'Ask for the old one back',
                  () => pick(change.asked ? 'keep' : 'ask'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  });
  if (!context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  switch (answer) {
    case 'see':
      await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => RoutinePage(routine!.id)));
    case 'ask':
      final taken = await part.ask(change, true);
      showNote(
        messenger,
        taken ? '$name will see that you asked.' : '$name changed it again meanwhile, so nothing was asked.',
      );
    case 'keep':
      await part.ask(change, false);
  }
}
