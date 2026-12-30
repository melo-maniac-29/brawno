// The phone goes from dark to light, or back, while a page is open: nothing keeps the old colours.
import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercises_tab.dart';
import 'package:fit_app/plans/plans_tab.dart';
import 'package:fit_app/progress/body_weight_page.dart';
import 'package:fit_app/progress/history_page.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/week/today_page.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/live_page.dart';
import 'package:fit_app/workout/routine_editor.dart';
import 'package:fit_app/workout/routine_page.dart';
import 'package:fit_app/you/workouts_page.dart';
import 'package:fit_app/you/you_tab.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'live_support.dart';
import 'support.dart';
import 'you_data.dart' show finished;

/// The words and icons on the page drawn in the ink or the dim of [colors].
List<String> drawnIn(WidgetTester tester, AppColors colors) {
  final found = <String>[];
  for (final paragraph in tester.allRenderObjects.whereType<RenderParagraph>()) {
    paragraph.text.visitChildren((span) {
      final color = span.style?.color;
      if (span is TextSpan && span.text != null && (color == colors.ink || color == colors.dim)) {
        found.add(span.text!);
      }
      return true;
    });
  }
  return found;
}

void main() {
  useLiveModel();
  late int routine;
  setUp(() async {
    settings.value = await store.settings();
    plansPart.value = PlansPart.week;
    routine = await upper();
    await finished('Monday', DateTime(2026, 12, 28, 18));
    await store.addBodyWeight(grams: 80000, atMs: DateTime(2026, 12, 28).millisecondsSinceEpoch);
  });

  final pages = <String, Widget Function()>{
    'Today': () => const Scaffold(body: TodayPage()),
    'Plans, a week': () => const Scaffold(body: PlansTab()),
    'Plans, one day': () {
      plansPart.value = PlansPart.day;
      return const Scaffold(body: PlansTab());
    },
    'Plans, mine': () {
      plansPart.value = PlansPart.mine;
      return const Scaffold(body: PlansTab());
    },
    'Exercises': () => const Scaffold(body: ExercisesTab()),
    'You': () => const Scaffold(body: YouTab()),
    'history of an exercise': () => const ExerciseHistoryPage(bench),
    'all workouts': () => const WorkoutsPage(),
    'body weight': () => const BodyWeightPage(),
    'a routine': () => RoutinePage(routine),
    'editing a routine': () => RoutineEditor(id: routine),
    'the workout': () => const LivePage(),
  };

  for (final MapEntry(key: name, value: page) in pages.entries) {
    for (final still in [false, true]) {
      testWidgets('$name, ${still ? 'without' : 'with'} animations', (tester) async {
        final phone = tester.platformDispatcher;
        phone.platformBrightnessTestValue = Brightness.dark;
        phone.accessibilityFeaturesTestValue = FakeAccessibilityFeatures(disableAnimations: still);
        addTearDown(phone.clearPlatformBrightnessTestValue);
        addTearDown(phone.clearAccessibilityFeaturesTestValue);
        tester.view
          ..physicalSize = const Size(360, 2400)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        if (name == 'the workout') await tester.runAsync(() => live.start(routine));
        await tester.pumpWidget(MaterialApp(theme: AppTheme.light, darkTheme: AppTheme.dark, home: page()));
        await tester.answer();
        await tester.answer();

        for (final (brightness, old) in [(Brightness.light, AppColors.dark), (Brightness.dark, AppColors.light)]) {
          phone.platformBrightnessTestValue = brightness;
          await tester.answer();
          expect(drawnIn(tester, old), isEmpty, reason: 'after turning ${brightness.name}');
        }
      });
    }
  }
}
