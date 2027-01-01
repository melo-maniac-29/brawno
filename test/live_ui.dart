// Finding and tapping things on the pages of a running workout.
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' as core;
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/live_page.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'live_support.dart';
import 'support.dart';

/// The main button of a set.
Finder done() => find.widgetWithText(BigButton, 'Done');

/// The marks of the sets, which open their sheet.
Finder marks() => find.bySemanticsLabel(RegExp(r', see and change the sets$')).first;

/// The set pills saying which set one is on.
Finder onSet(String words) => find.bySemanticsLabel('$words, see and change the sets');

/// A number on the set page, by what a screen reader says.
Finder number(String says) => find.bySemanticsLabel('$says, type a number');

extension LivePages on WidgetTester {
  /// Starts from a routine and shows the live page.
  Future<void> open({
    Future<int> Function()? routine,
    double textScale = 1,
    bool dark = true,
    Size size = const Size(360, 780),
  }) async {
    await runAsync(() async => live.start(await (routine ?? upper)()));
    await show(const LivePage(), textScale: textScale, dark: dark);
    if (size != const Size(360, 780)) {
      view.physicalSize = size;
      await pump();
    }
    await ready();
  }

  /// The whole workout, from the right end of the header.
  Future<void> seeAll() => hit(find.bySemanticsLabel(RegExp(r', see all$')));

  Future<void> finishNow() async {
    await seeAll();
    await hit(find.text('Finish now'));
  }

  /// Lets the core finish without letting the guard against double taps run out.
  Future<void> answerQuickly(int done) async {
    // The test's own time stands still meanwhile, however long the core takes.
    while (live.done != done) {
      await runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await pump();
    }
    await pump(const Duration(milliseconds: 50));
  }

  /// Waits out the moment in which what is new ignores taps.
  Future<void> ready() => pump(Settle.time);

  Future<void> hit(Finder finder) async {
    await ensureVisible(finder);
    await pump(const Duration(milliseconds: 500));
    await tap(finder);
    await answer();
    await ready();
  }

  /// What a screen reader goes through, in its order.
  List<String> readOrder() {
    final labels = <String>[];
    void walk(SemanticsNode node) {
      final data = node.getSemanticsData();
      final label = data.label.isNotEmpty ? data.label : data.tooltip;
      if (label.isNotEmpty && !data.flagsCollection.isHidden) labels.add(label);
      for (final child in node.debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder)) {
        walk(child);
      }
    }

    walk(binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!);
    return labels;
  }
}

extension Exercises on core.Workout {
  core.WorkoutExercise named(String id) => exercises.firstWhere((e) => e.exercise.id == id);
}
