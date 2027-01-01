import 'package:fit_app/app.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' show Section;
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' as core;
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/rest_alert.dart';
import 'package:flutter_test/flutter_test.dart';

import 'library_support.dart' show FakeClips;
import 'support.dart';

const bench = 'dumbbell-bench-press';
const pulldown = 'lat-pulldown';

/// Records what would have been asked of the phone.
class FakeAlert implements RestAlert {
  final log = <String>[];
  int? at;

  /// Whether Android lets the app post notifications, and what it answers when asked.
  var permitted = true;
  var grants = true;
  var asked = 0;

  /// Whether the alert now set comes without Android's banner.
  var quiet = false;

  /// What the clock on the lock screen says beside the time left. Null when there is none.
  String? clock;

  @override
  Future<bool> allowed() async => permitted;

  @override
  Future<bool> ask() async {
    asked++;
    return permitted = grants;
  }

  @override
  Future<void> schedule(int atMs, String body, {required String title, bool quiet = false, String? clock}) async {
    this.quiet = quiet;
    this.clock = clock;
    at = atMs;
    log.add('$atMs $body');
  }

  @override
  Future<void> cancel() async {
    at = clock = null;
    log.add('cancel');
  }
}

late FakeAlert alert;

/// The time the model sees.
var clock = 1000000;
final awake = <bool>[];

/// The 3D files, which never arrive unless a test says so.
final fakeClips = FakeClips();

/// A fresh model on the real core for every test.
void useLiveModel() {
  useRealStore();
  setUpAll(() => clips = fakeClips);
  final initial = settings.value;
  setUp(() {
    fakeClips.reset();
    clock = 1000000;
    awake.clear();
    alert = FakeAlert();
    settings.value = initial;
    live = newModel();
  });
}

LiveModel newModel() => LiveModel(alert: alert, now: () => clock, keepScreenOn: (on) async => awake.add(on));

core.PlannedSet planned({int? grams, int? reps, int? seconds, int? metres, int rest = 90}) => core.PlannedSet(
  setType: core.SetType.normal,
  target: core.Values(weightGrams: grams, reps: reps, durationS: seconds, distanceM: metres),
  restS: rest,
);

core.RoutineExercise item(String id, List<core.PlannedSet> sets, {List<String> alternatives = const []}) =>
    core.RoutineExercise(section: Section.workout, exerciseId: id, notes: '', sets: sets, alternatives: alternatives);

Future<int> saveRoutine(List<core.RoutineExercise> exercises, {String name = 'Upper'}) => store.saveRoutine(
  routine: core.Routine(id: 0, name: name, exercises: exercises),
);

/// Three sets of bench press at 22.5 kg for 10, then pulldown.
Future<int> upper({int rest = 90}) => saveRoutine([
  item(bench, List.filled(3, planned(grams: 22500, reps: 10, rest: rest))),
  item(pulldown, [planned(grams: 45000, reps: 12, rest: rest)]),
]);

extension Sets on LiveModel {
  List<core.WorkoutSet> get benchSets => workout!.exercises.first.sets;
  int get done => workout!.exercises.expand((e) => e.sets).where((s) => s.doneAtMs != null).length;
}

extension Change on core.Values {
  core.Values change({int? grams, int? reps}) => core.Values(
    weightGrams: grams ?? weightGrams,
    reps: reps ?? this.reps,
    durationS: durationS,
    distanceM: distanceM,
  );
}
