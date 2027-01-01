/// The ways into coaching: the rows under You and on the profile.
library;

import 'package:fit_app/coach/accept_page.dart';
import 'package:fit_app/coach/clients_page.dart';
import 'package:fit_app/coach/coach.dart';
import 'package:fit_app/coach/my_trainer_page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:material_ui/material_ui.dart';

Widget _row(BuildContext context, String label, Widget Function() page) => ValueRow(
  label,
  forward: true,
  onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page())),
);

/// Under You: only what the person has. Nothing at all for anyone else.
class CoachRows extends StatelessWidget {
  const CoachRows({super.key, this.trainer = true});

  /// Whether to have the row of one's own trainer, who may stand elsewhere on the page.
  final bool trainer;

  @override
  Widget build(BuildContext context) {
    final part = coaching;
    if (part == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: part,
      builder: (context, _) => Column(
        children: [
          if (part.hasTrainer && trainer) _row(context, 'My trainer', () => const MyTrainerPage()),
          if (part.isTrainer) _row(context, 'My clients', () => const ClientsPage()),
        ],
      ),
    );
  }
}

/// On the profile, for an adult: where a side one does not have yet begins. What one has is under
/// You alone.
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
          if (!part.hasTrainer) _row(context, 'I have a trainer’s code', () => const AcceptPage()),
          if (!part.isTrainer) _row(context, 'Coach someone', () => const ClientsPage()),
        ],
      ),
    );
  }
}
