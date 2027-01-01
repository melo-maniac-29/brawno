/// What the app asks by itself in a person's first two weeks: three things, never two on one
/// page. A fourth needs a place here first, and `test/workout/done_questions_test.dart` holds the order.
library;

import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/ui/type.dart';
import 'package:material_ui/material_ui.dart';

/// In the order they are asked: at the first rest (`askAboutAlerts`), and on the Done pages of the
/// second and the third workout.
enum Ask { restAlert, backup, trainingDays }

/// What the Done page of the [counted]th workout asks. Workouts of a warm-up alone are not counted.
Ask? askOnDone(int counted) => switch (counted) {
  2 => Ask.backup,
  3 => Ask.trainingDays,
  _ => null,
};

/// The how-manieth workout that counts this one is, if it is the latest: only its Done page says
/// or asks anything for the first time.
Future<int?> countedAt(int workoutId) async {
  final counted = [
    for (final w in await store.workouts(limit: 100))
      if (w.counts) w.id,
  ];
  return counted.firstOrNull == workoutId ? counted.length : null;
}

/// What the Done page of this workout asks.
Future<Ask?> askAfter(int workoutId) async => switch (await countedAt(workoutId)) {
  final counted? => askOnDone(counted),
  null => null,
};

/// Said once, on the first Done page of someone who came with a plan of their own, which is where
/// nothing is asked: what they get for starting at zero.
const ownPlanWords = 'Every workout and every graph stays. Nothing here is paid. A table of all sets is in Settings.';

class OwnPlanNote extends StatefulWidget {
  const OwnPlanNote(this.workoutId, {super.key});
  final int workoutId;

  @override
  State<OwnPlanNote> createState() => _OwnPlanNoteState();
}

class _OwnPlanNoteState extends State<OwnPlanNote> {
  var _say = false;

  @override
  void initState() {
    super.initState();
    _look();
  }

  Future<void> _look() async {
    try {
      if (await countedAt(widget.workoutId) != 1) return;
      // shortcut: "own plan" is read from there being no week in use, which a ready plan always
      // leaves; someone who built a whole week before the first workout is not told.
      if ((await store.weeks()).any((w) => w.active)) return;
      if (mounted) setState(() => _say = true);
    } on Object catch (e) {
      debugPrint('own plan: not said: $e');
    }
  }

  @override
  Widget build(BuildContext context) => !_say
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
          child: Text(ownPlanWords, style: AppType.text),
        );
}
