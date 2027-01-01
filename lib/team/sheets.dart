/// One person of the team workout: all their sets, and for the host the way to remove them.
library;

import 'package:fit_app/app.dart';
import 'package:fit_app/team/session.dart';
import 'package:fit_app/team/wire.dart';
import 'package:fit_app/team/words.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' show SetType, Values;
import 'package:fit_app/ui/parts.dart';
import 'package:material_ui/material_ui.dart';

Future<void> openPerson(BuildContext context, String id) => openSheet<void>(context, (_) => _PersonSheet(context, id));

/// Closes itself when the team workout it was about is gone.
class _Live extends StatelessWidget {
  const _Live(this.builder);
  final Widget Function(BuildContext context, TeamSession session) builder;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([team!, settings]),
    builder: (context, _) {
      final session = team!;
      if (session.attached) return builder(context, session);
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
        child: Text(session.notice ?? 'The workout together is over. Yours goes on.'),
      );
    },
  );
}

class _PersonSheet extends StatelessWidget {
  const _PersonSheet(this.page, this.id);
  final BuildContext page;
  final String id;

  @override
  Widget build(BuildContext context) => _Live((context, session) {
    final member = session.others.where((m) => m.id == id).firstOrNull;
    if (member == null) {
      return const Padding(
        padding: EdgeInsets.fromLTRB(24, 24, 24, 32),
        child: Text('They have left the workout together.'),
      );
    }
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetTitle(member.name, about: progressOf(session, member)),
          if (member.state.exercises.isEmpty)
            const Padding(padding: EdgeInsets.fromLTRB(24, 0, 24, 16), child: Text('No sets yet.')),
          for (final done in member.state.exercises) _done(context, session, done),
          if (session.hosting)
            SheetOption(Glyphs.removePerson, 'Remove from the workout together', () async {
              final sure = await confirm(
                context,
                title: 'Remove ${member.name}?',
                body: 'They will not be able to join this one again.',
                action: 'Remove',
                cancel: 'Let them stay',
              );
              if (!sure || !context.mounted) return;
              if (await attempt(page, () => session.remove(id)) && context.mounted) Navigator.pop(context);
            }),
          const SizedBox(height: 16),
        ],
      ),
    );
  });

  Widget _done(BuildContext context, TeamSession session, TeamDone done) {
    final c = context.colors;
    final kind = session.kindOf(done.slot, done.swapped, done.sets.firstOrNull ?? const TeamSet(0));
    final sets = setsText(
      [
        for (final s in done.sets)
          (Values(weightGrams: s.weightG, reps: s.reps, durationS: s.seconds, distanceM: s.metres), SetType.normal),
      ],
      kind,
      pounds: settings.value.pounds,
      miles: settings.value.miles,
    ).work;
    return MergeSemantics(
      child: Ruled(
        line: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(session.exerciseName(done.slot, done.swapped), style: Theme.of(context).textTheme.titleSmall),
            Text(sets, style: TextStyle(color: c.dim)),
          ],
        ),
      ),
    );
  }
}
