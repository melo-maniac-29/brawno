/// What happened to a planned workout while one was away, said once, with "OK".
library;

import 'package:fit_app/meet/meet.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// "Anu cancelled Legs at 18:30. Your own plan is back."
String cancelledWords(Meet meet) {
  final at = meet.starts.firstOrNull;
  return '${firstName(meet.host)} cancelled ${meet.title}'
      '${at == null ? '' : ' at ${timeOfDayText(at)}'}. Your own plan is back.';
}

/// Those of [today], and what was refused; the other cancelled ones are said in People.
class MeetNotes extends StatelessWidget {
  const MeetNotes(this.today, {super.key});
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final part = meets;
    if (part == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: part,
      builder: (context, _) {
        Widget note(String words, VoidCallback ok) => Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(words, style: AppType.text),
              TextAction('OK', ok),
            ],
          ),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (part.notice case final words?) note(words, part.read),
            for (final meet in part.all)
              if (meet.cancelled && meet.starts.any((at) => dayOf(at) == today))
                note(cancelledWords(meet), () => part.forget(meet.id)),
          ],
        );
      },
    );
  }
}
