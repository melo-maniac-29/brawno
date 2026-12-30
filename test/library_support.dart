import 'dart:async';
import 'dart:io';

import 'package:fit_app/app.dart';
import 'package:fit_app/library/clip_store.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Widget;

import 'support.dart';

const bench = 'dumbbell-bench-press';
const row = 'machine-seated-cable-row';

/// Stands in for the downloads: nothing goes near a network. A download ends
/// when the test says so.
class FakeClips extends ClipStore {
  // A folder that is not there, so that nothing counts as downloaded.
  FakeClips() : super(Directory('${Directory.systemTemp.path}/no-downloads'), {'clips': _All()});

  final asked = <String>[];
  Completer<void>? _download;

  /// Made on first use, so it belongs to the running test's zone.
  Completer<void> get download => _download ??= Completer();

  @override
  Future<void> ensure(String exerciseId, {required bool female}) {
    asked.add('$exerciseId ${female ? 'female' : 'male'}');
    return download.future;
  }

  /// What the page is told has arrived.
  ({int got, int total}) bytes = (got: 0, total: 0);

  @override
  ({int got, int total}) progress(String exerciseId, {required bool female}) => bytes;

  void reset() {
    bytes = (got: 0, total: 0);
    asked.clear();
    _download = null;
  }
}

/// Every shipped exercise has a clip.
class _All implements Map<String, dynamic> {
  @override
  bool containsKey(Object? key) => !'$key'.startsWith('custom:');

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Call once per test file.
FakeClips useFakeClips() {
  final fake = FakeClips();
  setUpAll(() => clips = fake);
  setUp(() {
    fake.reset();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform_views,
      (call) async => call.method == 'create' ? 1 : null,
    );
  });
  return fake;
}

PlannedSet planned({
  int? grams,
  int? reps,
  int? max,
  int rest = 90,
  int? duration,
  int? distance,
  SetType type = SetType.normal,
}) => PlannedSet(
  setType: type,
  target: Values(weightGrams: grams, reps: reps, durationS: duration, distanceM: distance),
  repsMax: max,
  restS: rest,
);

RoutineExercise entry(
  String id, {
  List<PlannedSet>? sets,
  List<String> alternatives = const [],
  Section section = Section.workout,
  String notes = '',
}) => RoutineExercise(
  section: section,
  exerciseId: id,
  notes: notes,
  sets: sets ?? [planned(), planned(), planned()],
  alternatives: alternatives,
);

extension LibraryTester on WidgetTester {
  /// A call into the core from the test itself.
  Future<T> core<T>(Future<T> Function() call) async => (await runAsync(call)) as T;

  Future<int> routine(String name, List<RoutineExercise> exercises) => core(
    () => store.saveRoutine(
      routine: Routine(id: 0, name: name, exercises: exercises),
    ),
  );

  /// For pages that make many calls into the core, one after another.
  Future<void> load(Widget page, {double textScale = 1, bool dark = true}) async {
    await show(page, textScale: textScale, dark: dark);
    await answer();
  }

  Future<void> hit(Finder finder) async {
    await ensureVisible(finder);
    await pump();
    await tap(finder);
    await answer();
    await pump(const Duration(milliseconds: 400));
  }
}

/// The native player of view [id] says it is ready, or that it could not.
Future<void> playerSays(WidgetTester tester, int id, String word) async {
  // The files are read away from the screen, which takes real time.
  await tester.runAsync(() async {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'player/$id',
      const StandardMethodCodec().encodeMethodCall(MethodCall(word, 'no')),
      (_) {},
    );
    await Future<void>.delayed(const Duration(milliseconds: 300));
  });
  await tester.answer();
}
