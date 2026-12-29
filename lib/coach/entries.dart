/// The ways into coaching: the rows under You and on the profile.
library;

import 'package:fit_app/coach/accept_page.dart';
import 'package:fit_app/coach/clients_page.dart';
import 'package:fit_app/coach/coach.dart';
import 'package:fit_app/coach/my_trainer_page.dart';
import 'package:fit_app/ui/page.dart';
import 'package:material_ui/material_ui.dart';

Widget _row(BuildContext context, String label, Widget Function() page) => Ruled(
  line: false,
  onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page())),
  child: Row(
    children: [
      Expanded(child: Text(label)),
      const Icon(Icons.chevron_right),
    ],
  ),
);

/// Under You: only what the person has. Nothing at all for anyone else.
class CoachRows extends StatelessWidget {
  const CoachRows({super.key});

  @override
  Widget build(BuildContext context) {
    final part = coaching;
    if (part == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: part,
      builder: (context, _) => Column(
        children: [
          if (part.hasTrainer) _row(context, 'My trainer', () => const MyTrainerPage()),
          if (part.isTrainer) _row(context, 'My clients', () => const ClientsPage()),
        ],
      ),
    );
  }
}

/// On the profile, for an adult: where either side begins.
class CoachStart extends StatelessWidget {
  const CoachStart({super.key});

  @override
  Widget build(BuildContext context) {
    final part = coaching;
    if (part == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: part,
      builder: (context, _) => Column(
        children: [
          part.hasTrainer
              ? _row(context, 'My trainer', () => const MyTrainerPage())
              : _row(context, 'I have a trainer’s code', () => const AcceptPage()),
          _row(context, part.isTrainer ? 'My clients' : 'Coach someone', () => const ClientsPage()),
        ],
      ),
    );
  }
}
