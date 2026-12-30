/// What a trainer changed, on the client's side: a calm line on Today and My week, and old beside new.
library;

import 'package:fit_app/coach/coach.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/week/day_sheet.dart';
import 'package:material_ui/material_ui.dart';

/// "Rahul changed Thursday"
String changeTitle(CoachChange change, String name) {
  final days = [for (final d in change.days) weekdayNames[d.day]];
  final what = days.length > 2 ? 'your plan' : days.join(' and ');
  return '$name changed $what';
}

String _now(CoachDay day) {
  if (day.old == day.new_) return '${day.new_}, with other exercises';
  return 'Was ${day.old ?? 'Rest'}, now ${day.new_ ?? 'Rest'}';
}

/// The changes not yet looked at. Nothing at all without any.
class ChangeNotes extends StatelessWidget {
  const ChangeNotes({super.key, this.side = 24, this.below = 0});

  /// The margin left and right, where the page does not have one of its own, and the room under
  /// the last one.
  final double side, below;

  @override
  Widget build(BuildContext context) {
    final part = coaching;
    if (part == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: part,
      builder: (context, _) {
        final fresh = part.changes.where((c) => !c.seen && !c.asked).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final change in fresh) _Note(change, side),
            if (fresh.isNotEmpty) SizedBox(height: below),
          ],
        );
      },
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.change, this.side);
  final CoachChange change;
  final double side;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final title = changeTitle(change, coaching!.mine?.name ?? 'Your trainer');
    return Padding(
      padding: EdgeInsets.fromLTRB(side, 8, side, 0),
      child: Material(
        color: c.up,
        borderRadius: BorderRadius.circular(3),
        child: InkWell(
          onTap: () => openChange(context, change),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              spacing: 16,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                      if (change.days.length == 1) Text(_now(change.days.single), style: TextStyle(color: c.dim)),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: c.dim),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Old beside new, with the way to ask for the old one back.
Future<void> openChange(BuildContext context, CoachChange change) async {
  final part = coaching!;
  final name = part.mine?.name ?? 'Your trainer';
  await part.seen(change);
  if (!context.mounted) return;
  final ask = await openSheet<bool>(
    context,
    (context) => SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetTitle(
            changeTitle(change, name),
            about: change.asked ? 'You asked for the old one back. $name decides.' : 'Your history stays.',
          ),
          for (final day in change.days) CompareRow(weekdayNames[day.day].substring(0, 3), day.old, day.new_),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                MainButton('OK', () => Navigator.pop(context)),
                SlantButton(
                  change.asked ? 'Do not ask for it back' : 'Ask for it back',
                  () => Navigator.pop(context, !change.asked),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
  if (ask != null) await part.ask(change, ask);
}
