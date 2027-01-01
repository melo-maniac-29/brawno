/// What is asked before a workout is saved, when there is something to say or to choose.
library;

import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/type.dart';
import 'package:material_ui/material_ui.dart';

/// How the workout is to end.
typedef Ending = ({bool delete, bool updatePlan});

class FinishSheet extends StatefulWidget {
  const FinishSheet({super.key, required this.done, required this.sets, required this.changed, this.lastSet});

  /// Working sets done, out of [sets]. A warm-up or a stretch is not counted.
  final int done, sets;

  /// Exercises or sets are not what was planned.
  final bool changed;

  /// "yesterday at 18:42", when the workout ends there and not now.
  final String? lastSet;

  /// Nothing at all was done, warm-up included.
  const FinishSheet.nothing({super.key}) : done = -1, sets = 0, changed = false, lastSet = null;

  @override
  State<FinishSheet> createState() => _FinishSheetState();
}

class _FinishSheetState extends State<FinishSheet> {
  var _updatePlan = false;

  bool get _nothing => widget.done < 0;

  String get _words {
    if (_nothing) return 'There is nothing to save. End this workout?';
    final done = widget.done;
    final count = done == 0
        ? 'No sets are done yet.'
        : widget.sets > done
        ? '$done of ${widget.sets} sets ${done == 1 ? 'is' : 'are'} done.'
        : '${plural(done, 'set')} ${done == 1 ? 'is' : 'are'} done.';
    final rest = switch (widget.lastSet) {
      final last? => 'Your last set was $last, so the workout ends there.',
      // The warm-up may be all there is.
      null => done == 0 ? 'What you did is saved.' : 'They are saved.',
    };
    return '$count $rest';
  }

  @override
  Widget build(BuildContext context) {
    void end({bool delete = false}) => Navigator.pop(context, (delete: delete, updatePlan: _updatePlan));
    return SingleChildScrollView(
      padding: const EdgeInsets.only(top: 24, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Headline(_nothing ? 'Nothing done yet' : 'Finish now?', AppType.sheet, header: true),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(_words, style: AppType.text),
          ),
          if (widget.changed) ...[
            const SizedBox(height: 8),
            SwitchRow(
              'Do it like this next time too',
              under: 'You changed exercises or sets today.',
              value: _updatePlan,
              onChanged: (on) => setState(() => _updatePlan = on),
            ),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: _nothing ? BigButton('Go on', () => Navigator.pop(context)) : BigButton('Finish', end),
          ),
          if (_nothing)
            Center(child: QuietAction('End it', () => end(delete: true)))
          else
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Wrap(
                spacing: 32,
                children: [
                  QuietAction('Go on', () => Navigator.pop(context)),
                  QuietAction('Delete it', () => end(delete: true)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
