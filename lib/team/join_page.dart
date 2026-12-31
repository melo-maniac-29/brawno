/// What one is asked into, before saying yes.
library;

import 'package:fit_app/library/wording.dart';
import 'package:fit_app/team/beside.dart';
import 'package:fit_app/team/session.dart';
import 'package:fit_app/team/team_page.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/sections.dart';
import 'package:material_ui/material_ui.dart';

class JoinPage extends StatefulWidget {
  const JoinPage(this.preview, {super.key, this.code, this.invited});
  final Preview preview;
  final String? code, invited;

  @override
  State<JoinPage> createState() => _JoinPageState();
}

class _JoinPageState extends State<JoinPage> {
  var _busy = false;

  Future<List<String>> _names() async {
    final routine = widget.preview.routine;
    final shipped = await exercisesById(routine.ids.where((id) => !routine.own.containsKey(id)));
    return [for (final id in routine.ids) routine.own[id]?.name ?? shipped[id]!.name];
  }

  Future<void> _join() async {
    if (_busy) return;
    setState(() => _busy = true);
    final navigator = Navigator.of(context);
    beside?.stay();
    final done = await attempt(
      context,
      () => leavingTheOther(context, () => team!.join(widget.preview, code: widget.code, invited: widget.invited)),
    );
    if (done && team!.attached) return showTeamWorkout(navigator);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final routine = widget.preview.routine;
    final host = widget.preview.host;
    final big = isBigText(context);
    return SubPage(
      top: const PageTop(back: true),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              children: [
                Say('${host.isEmpty ? 'Someone' : host} invites you to train.'),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                  child: Semantics(
                    header: true,
                    child: Text(routine.name, style: Theme.of(context).textTheme.headlineLarge),
                  ),
                ),
                Loader(
                  part: true,
                  load: _names,
                  builder: (context, names) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ...inSections(names.indexed, (entry) => routine.parts[entry.$1], (entry) {
                        final (i, name) = entry;
                        return MergeSemantics(
                          child: Ruled(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(name),
                                Text(
                                  [
                                    plural(routine.sets[i], 'set'),
                                    if (routine.reps[i] case final reps when reps.isNotEmpty)
                                      'of $reps ${reps == '1' ? 'rep' : 'reps'}',
                                  ].join(' '),
                                  style: TextStyle(color: c.dim),
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                    ],
                  ),
                ),
                // Large words would leave no room for the list above a pinned switch.
                if (big) const HideWeightsRow(),
              ],
            ),
          ),
          if (!big) const HideWeightsRow(),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                if (live.workout != null)
                  Text('Your workout comes with you. Nothing is lost.', style: TextStyle(color: c.dim)),
                MainButton('Join', _busy ? null : _join),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
