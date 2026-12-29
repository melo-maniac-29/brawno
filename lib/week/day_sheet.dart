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

/// A sheet over the lower part of the page.
Future<T?> openSheet<T>(BuildContext context, WidgetBuilder builder) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.9),
  // The button that opened it was about here; a double tap must not press what took its place.
  builder: (context) => Settle(child: SafeArea(child: builder(context))),
);

/// The name of a sheet and a line about it.
class SheetTitle extends StatelessWidget {
  const SheetTitle(this.title, {super.key, this.about});
  final String title;
  final String? about;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: Theme.of(context).textTheme.headlineMedium!.copyWith(fontSize: 22)),
        ),
        if (about != null) Text(about!, style: TextStyle(color: context.colors.dim)),
      ],
    ),
  );
}

/// One thing to do, with its sign.
class SheetOption extends StatelessWidget {
  const SheetOption(this.icon, this.label, this.onTap, {super.key, this.under});
  final IconData icon;
  final String label;
  final String? under;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Ruled(
        line: false,
        minHeight: 60,
        onTap: onTap,
        child: Row(
          spacing: 16,
          children: [
            Icon(icon, size: 22),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: text.titleSmall),
                  if (under != null) Text(under!, style: text.bodySmall!.copyWith(color: context.colors.dim)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A few things to do, under [title]. The one chosen is the answer.
Future<T?> chooseOption<T>(
  BuildContext context, {
  required String title,
  String? about,
  required List<(T, IconData, String, String?)> options,
}) => openSheet<T>(
  context,
  (context) => SingleChildScrollView(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(title, about: about),
        for (final (value, icon, label, under) in options)
          SheetOption(icon, label, () => Navigator.pop(context, value), under: under),
        const SizedBox(height: 16),
      ],
    ),
  ),
);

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
            under: routineSummary(routine),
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

/// The old week beside the new one, before anything changes. True to replace it.
Future<bool> confirmReplace(BuildContext context, List<String?> old, List<String?> next) async =>
    await openSheet<bool>(context, (context) {
      final c = context.colors;
      final style = Theme.of(context).textTheme.titleSmall!;
      return SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetTitle(
              'Replace your week?',
              about: 'It starts today. Your old week is kept, so you can go back. Your history stays.',
            ),
            for (var i = 0; i < 7; i++)
              MergeSemantics(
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
                          child: Text(weekdayNames[i].substring(0, 3), style: style.copyWith(color: c.dim)),
                        ),
                      ),
                      Expanded(
                        child: Text(old[i] ?? 'Rest', style: style.copyWith(color: c.dim)),
                      ),
                      Icon(Icons.chevron_right, color: c.dim, semanticLabel: 'becomes'),
                      Expanded(child: Text(next[i] ?? 'Rest', style: style)),
                    ],
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  MainButton('Replace my week', () => Navigator.pop(context, true)),
                  SideButton('Not now', () => Navigator.pop(context, false)),
                ],
              ),
            ),
          ],
        ),
      );
    }) ??
    false;

/// Takes a new week into use. When one is in use, old and new are shown side by side first. It ends
/// on the Today tab, or with [keepBelow] on what was there before.
Future<void> takeWeek(
  BuildContext context, {
  required List<String?> next,
  required Future<void> Function() use,
  bool keepBelow = false,
}) async {
  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  Week? old;
  var names = <String?>[];
  if (!await attempt(context, () async {
    old = await activeWeek();
    if (old != null) names = weekNames(old!, (await loadRoutines()).byId);
  })) {
    return;
  }
  if (!context.mounted) return;
  if (old != null && !await confirmReplace(context, names, next)) return;
  if (!context.mounted || !await attempt(context, use)) return;
  showNote(messenger, old == null ? 'Your new week is on.' : 'Your new week is on. The old one is kept.');
  if (!keepBelow) return goHome(navigator);
  dataChanged.value++;
  navigator.pop();
}
