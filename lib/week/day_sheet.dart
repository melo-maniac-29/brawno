/// The sheets of the week: what to do with a day, a workout to put there, and old beside new.
library;

import 'package:fit_app/app.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/plans/paged_plans.dart';
import 'package:fit_app/plans/plan_row.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/rows.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/week/week.dart';
import 'package:material_ui/material_ui.dart';

/// A workout taken from the list: one of the person's routines, a shipped one-day workout, or an
/// empty one.
typedef Choice = ({Routine? routine, PlanCard? plan});

/// The id of the routine for a choice, keeping a shipped workout among the person's own first.
Future<int> routineOf(Choice choice) async =>
    choice.routine?.id ?? await store.keepRoutine(routine: (await choice.plan!.open()).routines.single);

/// Lets a workout be picked: a routine of one's own or a one-day workout, or with [allowEmpty] one
/// without exercises yet.
Future<Choice?> pickWorkout(
  BuildContext context, {
  required String title,
  required String about,
  bool allowEmpty = false,
}) async {
  final routines = await loadRoutines();
  if (!context.mounted) return null;
  return openSheet<Choice>(context, (context) {
    void pick(Choice choice) => Navigator.pop(context, choice);
    return PagedPlans(
      shrinkWrap: true,
      filter: planFilter(oneDay: true),
      row: (plan) => WorkoutRow(plan, showPlace: true, onTap: () => pick((routine: null, plan: plan))),
      leading: [
        SheetTitle(title, about: about),
        if (allowEmpty) SheetOption(Icons.add, 'Empty workout', () => pick((routine: null, plan: null))),
        if (routines.list.isNotEmpty) const SectionTitle('My routines'),
        for (final routine in routines.list)
          DayRow(
            name: routine.name,
            under: [
              muscleLine(routine, routines.exercises),
              routineSummary(routine, routines.exercises),
            ].where((line) => line.isNotEmpty).join('. '),
            picture: routinePicture(routine, routines.exercises),
            pictureFirst: true,
            trailing: Icons.chevron_right,
            onTap: () => pick((routine: routine, plan: null)),
          ),
        const SectionTitle('One-day workouts'),
      ],
    );
  });
}

/// What a day held beside what it holds now.
class CompareRow extends StatelessWidget {
  const CompareRow(this.day, this.old, this.next, {super.key});
  final String day;
  final String? old, next;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final style = Theme.of(context).textTheme.titleSmall!;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
        child: Row(
          spacing: 8,
          children: [
            SizedBox(
              width: 44,
              child: FittedBox(
                alignment: Alignment.centerLeft,
                fit: BoxFit.scaleDown,
                child: Text(day, style: style.copyWith(color: c.dim)),
              ),
            ),
            Expanded(
              child: Text(old ?? 'Rest', style: style.copyWith(color: c.dim)),
            ),
            Icon(Icons.chevron_right, color: c.dim, semanticLabel: 'becomes'),
            Expanded(child: Text(next ?? 'Rest', style: style)),
          ],
        ),
      ),
    );
  }
}

/// What to do with the day [day], which holds [routine]. [also] are the other days that have it.
Future<String?> chooseDayOption(
  BuildContext context, {
  required int day,
  required Routine? routine,
  required Map<String, Exercise> exercises,
  required List<String> also,
  String copy = 'Only in your copy',
  List<(String, IconData?, String, String?)> more = const [],
}) => chooseOption<String>(
  context,
  title: weekdayNames[day],
  about: routine == null ? 'Rest day' : '${routine.name}, ${routineMinutes(routine, exercises)} min',
  options: [
    ('put', Icons.swap_horiz, routine == null ? 'Put a workout here' : 'Put another workout here', null),
    if (routine != null) ...[
      ('move', Icons.swap_vert, 'Move to another day', 'The two days swap places'),
      (
        'edit',
        Icons.edit_outlined,
        'Change the exercises',
        also.isEmpty ? copy : 'Changes it on ${also.join(' and ')} too',
      ),
      ('rest', Icons.dark_mode_outlined, 'Make it a rest day', null),
    ],
    ...more,
  ],
);

/// The day to swap [from] with.
Future<int?> chooseSwap(BuildContext context, List<String?> names, int from) => chooseOption<int>(
  context,
  title: 'Move ${names[from]}',
  about: 'Pick the day. The two days swap places.',
  options: [
    for (var i = 0; i < 7; i++)
      if (i != from)
        (i, names[i] == null ? Icons.dark_mode_outlined : Icons.fitness_center, weekdayNames[i], names[i] ?? 'Rest'),
  ],
);

/// What the person chose when asked about a new week.
enum Take { now, later }

/// What is there now beside the new week, before anything changes. Null to leave it.
Future<Take?> confirmReplace(
  BuildContext context,
  List<String?> old,
  List<String?> next, {
  required String oldName,
  required String nextName,
  required bool replacing,
  required bool changes,
  required bool canSave,
  String? title,
  String? about,
  String? action,
}) => openSheet<Take>(context, (context) {
  final c = context.colors;
  final style = Theme.of(context).textTheme.titleSmall!;
  return SingleChildScrollView(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(
          title ?? (replacing ? 'Replace your week?' : 'Use this week?'),
          about:
              about ??
              [
                'It starts today.',
                if (replacing) 'Your old week is kept, so you can go back.',
                if (changes) 'Your changes to single days from today on are dropped.',
                'Your history stays.',
              ].join(' '),
        ),
        // Days of two weeks can have the same names, so each column says whose they are.
        MergeSemantics(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            child: Row(
              spacing: 8,
              children: [
                const SizedBox(width: 44),
                Expanded(
                  child: Text(oldName, style: style.copyWith(color: c.dim)),
                ),
                Icon(Icons.chevron_right, color: c.dim, semanticLabel: 'becomes'),
                Expanded(child: Text(nextName, style: style)),
              ],
            ),
          ),
        ),
        for (var i = 0; i < 7; i++) CompareRow(weekdayNames[i].substring(0, 3), old[i], next[i]),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              MainButton(
                action ?? (replacing ? 'Replace my week' : 'Start this week'),
                () => Navigator.pop(context, Take.now),
              ),
              if (canSave) SlantButton('Save for later', () => Navigator.pop(context, Take.later)),
              SlantButton('Not now', () => Navigator.pop(context)),
            ],
          ),
        ),
      ],
    ),
  );
});

/// Takes a new week into use. When one is in use, or single days from today on were changed, what is
/// there is shown beside the new one first, and with [later] it can be saved for later instead. It
/// ends on the Today tab, or with [keepBelow] on what was there before.
Future<void> takeWeek(
  BuildContext context, {
  required String name,
  required List<String?> next,
  required Future<void> Function() use,
  Future<void> Function()? later,
  bool keepBelow = false,
  bool quiet = false,
}) async {
  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  Week? old;
  var changes = false;
  var names = <String?>[];
  if (!await attempt(context, () async {
    final now = today();
    old = await activeWeek();
    // Only dates the person changed: those a first week was begun with are not told.
    final shown = await viewOverview(now);
    changes = shown.coming.isNotEmpty || shown.days.skip(now.weekday - 1).any((d) => d.changed);
    if (old == null && !changes) return;
    final routines = (await loadRoutines()).byId;
    names = old != null ? weekNames(old!, routines) : [for (final day in shown.days) routines[day.routineId]?.name];
  })) {
    return;
  }
  if (!context.mounted) return;
  if (old != null || changes) {
    final chosen = await confirmReplace(
      context,
      names,
      next,
      // Without a week, only changed days are there to lose.
      oldName: old?.name ?? 'Now',
      nextName: name,
      replacing: old != null,
      changes: changes,
      canSave: later != null,
    );
    if (chosen == Take.later) return later!();
    if (chosen != Take.now) return;
  }
  if (!context.mounted || !await attempt(context, use)) return;
  if (!quiet) showNote(messenger, old == null ? 'Your new week is on.' : 'Your new week is on. The old one is kept.');
  if (!keepBelow) return goHome(navigator);
  dataChanged.value++;
  navigator.pop();
}
