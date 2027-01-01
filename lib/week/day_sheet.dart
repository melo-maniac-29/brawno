/// The sheets of a plan: what to do with a day, a workout to put there, and changing plans.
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
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/week/week.dart';
import 'package:material_ui/material_ui.dart';

/// A workout taken from the list: one of the person's own, a single one of ours, or an empty one.
typedef Choice = ({Routine? routine, PlanCard? plan});

/// The id of the routine for a choice, keeping a shipped workout among the person's own first.
Future<int> routineOf(Choice choice) async =>
    choice.routine?.id ?? await store.keepRoutine(routine: (await choice.plan!.open()).routines.single);

/// Lets a workout be picked: one of one's own or a single one of ours, or with [allowEmpty] one
/// without exercises yet.
Future<Choice?> pickWorkout(
  BuildContext context, {
  required String title,
  required String about,
  bool allowEmpty = false,
  List<({String name, Plans plans})> friends = const [],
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
        if (allowEmpty) SheetOption(Glyphs.plus, 'Start with nothing in it', () => pick((routine: null, plan: null))),
        if (routines.list.isNotEmpty) const SectionTitle('Your workouts'),
        for (final routine in routines.list)
          DayRow(
            name: routine.name,
            under: [
              muscleLine(routine, routines.exercises),
              routineSummary(routine, routines.exercises),
            ].where((line) => line.isNotEmpty).join('. '),
            trailing: Glyphs.forward,
            onTap: () => pick((routine: routine, plan: null)),
          ),
        for (final friend in friends)
          SheetOption(Glyphs.friends, 'Shared by ${friend.name}', () async {
            final found = await openSheet<Choice>(context, (context) => _Shared(friend.name, friend.plans));
            if (found != null && context.mounted) pick(found);
          }),
        const SectionTitle('Single workouts'),
      ],
    );
  });
}

/// The single workouts a friend has published, on a sheet over the other ones.
class _Shared extends StatelessWidget {
  const _Shared(this.name, this.plans);
  final String name;
  final Plans plans;

  @override
  Widget build(BuildContext context) => PagedPlans(
    shrinkWrap: true,
    source: plans,
    filter: planFilter(oneDay: true),
    heading: 'Shared by $name',
    empty: '$name has shared no single workouts.',
    row: (plan) => WorkoutRow(plan, onTap: () => Navigator.pop(context, (routine: null, plan: plan))),
  );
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
            Semantics(
              label: 'becomes',
              child: Glyph(Glyphs.forward, size: 16, color: c.dim),
            ),
            Expanded(child: Text(next ?? 'Rest', style: style)),
          ],
        ),
      ),
    );
  }
}

/// What to do with the day [day], which holds [routine]. [also] are the other days that have it,
/// and [copy] says that a change stays here.
Future<String?> chooseDayOption(
  BuildContext context, {
  required int day,
  required Routine? routine,
  required Map<String, Exercise> exercises,
  required List<String> also,
  String copy = 'Only in your plan',
  List<(String, Glyphs?, String, String?)> more = const [],
  String? about,
  String? editSays,
  String? seeSays,
}) => chooseOption<String>(
  context,
  title: '${weekdayNames[day]}s',
  about: about ?? (routine == null ? 'Rest' : '${routine.name}, ${routineMinutes(routine, exercises)} min'),
  options: [
    if (routine != null && seeSays != null) ('open', null, 'See the exercises', seeSays),
    if (routine != null) ('move', null, 'Move it to another day', 'The two days change places'),
    ('put', null, routine == null ? 'Put a workout on it' : 'Another workout', null),
    if (routine != null) ...[
      (
        'edit',
        null,
        'Change the exercises',
        editSays ?? (also.isEmpty ? copy : 'Also on ${also.map((d) => '${d}s').join(' and ')}'),
      ),
      ('rest', null, 'Rest on ${weekdayNames[day]}s', null),
    ],
    ...more,
  ],
);

/// The day to change places with [from].
Future<int?> chooseSwap(BuildContext context, List<String?> names, int from) => chooseOption<int>(
  context,
  title: 'Move ${names[from]} to',
  options: [
    for (var i = 0; i < 7; i++)
      if (i != from) (i, null, weekdayNames[i], names[i] ?? 'Rest'),
  ],
);

/// What the person chose when asked about a new plan.
enum Take { now, later }

/// What starts and what is kept, before anything changes. Null to leave it.
Future<Take?> confirmReplace(
  BuildContext context, {
  required String title,
  required String body,
  required String action,
  bool canKeep = false,
}) => openSheet<Take>(
  context,
  (context) => SingleChildScrollView(
    padding: const EdgeInsets.only(bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(title),
        for (final paragraph in body.split('\n\n'))
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(paragraph, style: AppType.text),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: BigButton(action, () => Navigator.pop(context, Take.now)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 32,
            children: [
              if (canKeep) QuietAction('Save for later', () => Navigator.pop(context, Take.later)),
              QuietAction('Not now', () => Navigator.pop(context)),
            ],
          ),
        ),
      ],
    ),
  ),
);

/// "Mon, Wed and Fri".
String _and(List<String> words) =>
    words.length < 2 ? words.join() : '${words.sublist(0, words.length - 1).join(', ')} and ${words.last}';

/// Takes a new plan into use. When one is in use, or single days from today on were changed, what
/// starts and what is kept is said first, and with [later] the new one can be kept for later
/// instead. It ends on the Today tab, or with [keepBelow] on what was there before.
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
  if (!await attempt(context, () async {
    final now = today();
    old = await activeWeek();
    // Only dates the person changed: those a first plan was begun with are not told.
    final shown = await viewOverview(now);
    changes = shown.coming.isNotEmpty || shown.days.skip(now.weekday - 1).any((d) => d.changed);
  })) {
    return;
  }
  if (!context.mounted) return;
  if (old != null || changes) {
    final days = daysOf(next)?.split(', ') ?? const [];
    final chosen = await confirmReplace(
      context,
      title: old == null ? 'Use this plan?' : 'Change your plan?',
      body: [
        '“$name” starts today, on ${_and(days)}.',
        [
          if (old != null) '“${old!.name}” is saved in Plans.',
          'What you did stays.',
          if (changes) 'Changes you made to single days are lost.',
        ].join(' '),
      ].join('\n\n'),
      action: old == null ? 'Use it' : 'Change it',
      canKeep: later != null,
    );
    if (chosen == Take.later) return later!();
    if (chosen != Take.now) return;
  }
  if (!context.mounted || !await attempt(context, use)) return;
  if (!quiet) showNote(messenger, old == null ? 'Your new plan is on.' : 'Your new plan is on. The old one is saved.');
  if (!keepBelow) return goHome(navigator);
  dataChanged.value++;
  navigator.pop();
}
