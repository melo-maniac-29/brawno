/// Everything about the team workout that does not belong on the workout itself.
library;

import 'package:fit_app/app.dart';
import 'package:fit_app/team/invite_page.dart';
import 'package:fit_app/team/session.dart';
import 'package:fit_app/team/strip.dart';
import 'package:fit_app/team/wire.dart';
import 'package:fit_app/team/words.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' show SetType, Values;
import 'package:material_ui/material_ui.dart';

void openInvite(BuildContext context) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const InvitePage()));

Future<void> openTeamSheet(BuildContext context) => openSheet<void>(context, (_) => _TeamSheet(context));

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
        child: Text(session.notice ?? 'The team workout is over. Yours goes on.'),
      );
    },
  );
}

class _TeamSheet extends StatelessWidget {
  const _TeamSheet(this.page);

  /// The page under the sheet, which stays when it closes.
  final BuildContext page;

  @override
  Widget build(BuildContext context) => _Live((context, session) {
    final c = context.colors;
    final small = Theme.of(context).textTheme.bodySmall!.copyWith(color: c.dim);
    void close() => Navigator.pop(context);
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetTitle('Team workout', about: session.others.isEmpty ? 'Only you so far.' : null),
          for (final member in session.others)
            MergeSemantics(
              child: Ruled(
                minHeight: 64,
                onTap: () {
                  close();
                  openPerson(page, member.id);
                },
                child: Row(
                  spacing: 16,
                  children: [
                    Letters(member.name, finished: member.state.finished, away: session.away(member)),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(member.name),
                          Text(
                            [
                              if (member.n > 0) nameOfExercise(session, member.state),
                              progressOf(session, member),
                              if (session.away(member)) 'away',
                            ].join(', '),
                            style: small,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (session.hosting)
            SheetOption(Icons.person_add_alt, 'Invite', () {
              close();
              openInvite(page);
            }),
          SwitchRow(
            'Hide my weights',
            under: session.unsent ?? 'Others see your reps, not your weights.',
            value: session.hideWeights,
            onChanged: (on) => session.hideWeights = on,
          ),
          SwitchRow('Cheers', value: session.cheersOn, onChanged: (on) => session.cheersOn = on),
          SheetOption(Icons.logout, 'Leave the team workout', () async {
            close();
            await session.leave();
          }, under: 'Your workout goes on.'),
          if (session.hosting)
            SheetOption(Icons.stop_circle_outlined, 'End it for everyone', () async {
              final sure = await confirm(
                context,
                title: 'End it for everyone?',
                body: 'Everyone keeps their own workout.',
                action: 'End it',
                cancel: 'Go on training',
              );
              if (!sure || !context.mounted) return;
              if (await attempt(page, session.end) && context.mounted) close();
            }),
          const SizedBox(height: 16),
        ],
      ),
    );
  });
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
        child: Text('They have left the team workout.'),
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
          if (session.cheersOn)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final cheer in Cheer.values)
                    SlantButton(cheer.words, () {
                      final messenger = ScaffoldMessenger.of(page);
                      session.cheer(cheer, to: id);
                      Navigator.pop(context);
                      showNote(messenger, 'Sent to ${member.name}.');
                    }),
                ],
              ),
            ),
          if (session.hosting)
            SheetOption(Icons.person_remove_outlined, 'Remove from the team workout', () async {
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
