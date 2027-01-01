/// Asked once, on the Done page of the second workout: keep the workouts in your own Google Drive?
library;

import 'package:fit_app/progress/drive.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/workout/questions.dart';
import 'package:material_ui/material_ui.dart';

class BackupAsk extends StatefulWidget {
  const BackupAsk(this.workoutId, {super.key});
  final int workoutId;

  @override
  State<BackupAsk> createState() => _BackupAskState();
}

class _BackupAskState extends State<BackupAsk> {
  var _ask = false;

  @override
  void initState() {
    super.initState();
    _look();
  }

  Future<void> _look() async {
    // Nothing to offer on a phone without Google's services, or where it is on.
    if (driveBackup?.on ?? true) return;
    try {
      if (await askAfter(widget.workoutId) != Ask.backup) return;
      if (mounted) setState(() => _ask = true);
    } on Object catch (e) {
      // Settings has the switch.
      debugPrint('backup: not asked: $e');
    }
  }

  /// Google asks which account. Closing its question leaves ours, to try again or to say no.
  Future<void> _yes() async {
    final messenger = ScaffoldMessenger.of(context);
    var on = false;
    if (!await attempt(context, () async => on = await driveBackup!.turnOn()) || !on) return;
    if (mounted) setState(() => _ask = false);
    showNote(messenger, 'Your workouts are kept in your Google Drive after each workout.');
  }

  @override
  Widget build(BuildContext context) => !_ask
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Keep your workouts safe?', style: AppType.say),
              const SizedBox(height: 4),
              Text('They go to your own Google Drive.', style: AppType.text),
              Wrap(
                spacing: 32,
                children: [QuietAction('Yes', _yes), QuietAction('Not now', () => setState(() => _ask = false))],
              ),
            ],
          ),
        );
}
