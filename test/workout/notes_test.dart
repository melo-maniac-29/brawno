/// The parts every page shares: a question, a name, a note, and a page that did not load.
library;

import 'dart:async';

import 'package:fit_app/app.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support.dart';
import '../you_data.dart';

void main() {
  /// A page with one button that does [open], and what it answered.
  Future<List<Object?>> page(
    WidgetTester tester,
    Future<Object?> Function(BuildContext context) open, {
    double scale = 1,
    bool dark = true,
    Size size = const Size(360, 780),
  }) async {
    final answers = <Object?>[];
    await tester.show(
      Scaffold(
        body: Builder(
          builder: (context) =>
              TextButton(onPressed: () async => answers.add(await open(context)), child: const Text('open')),
        ),
      ),
      textScale: scale,
      dark: dark,
    );
    tester.view.physicalSize = size;
    await tester.pump();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    // A sheet takes no tap at once, so a double tap cannot answer it.
    await tester.pump(const Duration(milliseconds: 400));
    return answers;
  }

  Future<bool> delete(BuildContext context) =>
      confirm(context, title: 'Delete this workout?', body: 'It cannot be brought back.', action: 'Delete');

  testWidgets('a question takes nothing away by accident', (tester) async {
    var answers = await page(tester, delete);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Cancel'), findsNothing);
    // What takes something away is never the bright button.
    expect(tester.widget<BigButton>(find.byType(BigButton)).kind, BigKind.second);
    await tester.tap(find.text('Keep it'));
    await tester.pumpAndSettle();
    expect(answers, [false]);

    answers = await page(tester, delete);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(answers, [false], reason: 'back keeps');

    answers = await page(tester, delete);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(answers, [false], reason: 'a tap outside keeps');

    answers = await page(tester, delete);
    await tester.tap(find.widgetWithText(BigButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(answers, [true]);
  });

  testWidgets('the answer that keeps is read first', (tester) async {
    final handle = tester.ensureSemantics();
    await page(tester, delete);
    final said = tester.semantics.simulatedAccessibilityTraversal().map((n) => n.label).toList();
    expect(said.indexOf('Keep it'), lessThan(said.indexOf('Delete')));
    expect(said.indexOf('Delete this workout?'), lessThan(said.indexOf('Keep it')));
    handle.dispose();
  });

  testWidgets('where all could be lost, keeping is the bright button', (tester) async {
    final answers = await page(
      tester,
      (context) => confirm(
        context,
        title: 'Replace everything?',
        body: '**On this phone now:** 3 workouts.',
        action: 'Replace everything',
        cancel: 'Keep what I have',
        grave: true,
      ),
    );
    expect(find.widgetWithText(BigButton, 'Keep what I have'), findsOneWidget);
    expect(tester.widget<BigButton>(find.byType(BigButton)).kind, BigKind.main);
    expect(find.textContaining('**'), findsNothing);
    await tester.tap(find.widgetWithText(QuietAction, 'Replace everything'));
    await tester.pumpAndSettle();
    expect(answers, [true]);
  });

  testWidgets('a name is asked in a sheet, and saved without the spaces around it', (tester) async {
    Future<String?> ask(BuildContext context) => askName(context, title: 'Name of the week', name: 'Mine');
    var answers = await page(tester, ask);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.enterText(find.byType(TextField), ' Winter ');
    await tester.tap(find.widgetWithText(BigButton, 'Save'));
    await tester.pumpAndSettle();
    expect(answers, ['Winter']);
    answers = await page(tester, ask);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(answers, [null]);
  });

  testWidgets('a choice marks the one in use', (tester) async {
    final answers = await page(
      tester,
      (context) => choose(context, 'Light or dark', [('As the phone', 0), ('Dark', 1)], current: 1),
    );
    final handle = tester.ensureSemantics();
    expect(tester.getSemantics(find.text('Dark')), isSemantics(isSelected: true));
    handle.dispose();
    await tester.tap(find.text('As the phone'));
    await tester.pumpAndSettle();
    expect(answers, [0]);
  });

  testWidgets('a note goes after six seconds, and one at a time', (tester) async {
    await page(tester, (context) async {
      final messenger = ScaffoldMessenger.of(context);
      showNote(messenger, 'First.');
      showNote(messenger, 'Second.');
      return null;
    });
    expect(find.text('First.'), findsNothing);
    expect(tester.getSize(find.byType(SnackBar)).height, greaterThanOrEqualTo(56));
    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
    expect(find.text('Second.'), findsNothing);
  });

  testWidgets('with a screen reader a note stays until the next tap, and Undo can be reached', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      accessibleNavigation: true,
    );
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    var undone = 0;
    final handle = tester.ensureSemantics();
    await page(tester, (context) async {
      showNote(ScaffoldMessenger.of(context), 'Taken out.', undo: () => undone++);
      return null;
    });
    await tester.pump(const Duration(seconds: 30));
    expect(find.text('Taken out.'), findsOneWidget);
    tester.semantics.tap(find.semantics.byLabel('Undo'));
    await tester.pumpAndSettle();
    expect(undone, 1);
    expect(find.text('Taken out.'), findsNothing);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(200, 300));
    await tester.pumpAndSettle();
    expect(find.text('Taken out.'), findsNothing);
    handle.dispose();
  });

  testWidgets('a page that did not load says the workouts are safe, and tries again', (tester) async {
    var tries = 0;
    await tester.show(
      Scaffold(
        body: Loader<int>(
          load: () async => ++tries == 1 ? throw StateError('database is locked') : tries,
          builder: (context, data) => Text('loaded $data'),
        ),
      ),
    );
    expect(find.text('That did not load'), findsOneWidget);
    expect(find.text('Your workouts are safe on this phone.'), findsOneWidget);
    expect(find.textContaining('locked'), findsNothing, reason: 'the words of the error go to the log');
    await tester.tapAndAnswer(find.widgetWithText(BigButton, 'Try again'));
    expect(find.text('loaded 2'), findsOneWidget);
  });

  testWidgets('a hidden page does not load on a change, and loads once when it is seen', (tester) async {
    var loads = 0;
    Widget page({required bool seen}) => MaterialApp(
      home: TickerMode(
        enabled: seen,
        child: Loader<int>(load: () async => ++loads, builder: (context, data) => Text('loaded $data')),
      ),
    );
    await tester.pumpWidget(page(seen: true));
    await tester.pump();
    expect(loads, 1);
    await tester.pumpWidget(page(seen: false));
    dataChanged.value++;
    await tester.pump();
    expect(loads, 1, reason: 'nobody sees it');
    await tester.pumpWidget(page(seen: true));
    await tester.pump();
    expect(loads, 2);
    expect(find.text('loaded 2'), findsOneWidget);
    dataChanged.value++;
    await tester.pump();
    expect(loads, 3, reason: 'a page one looks at follows the change');

    // Under another page it waits too.
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const Text('over'))));
    await tester.pumpAndSettle();
    dataChanged.value++;
    await tester.pump();
    expect(loads, 3);
    navigator.pop();
    await tester.pumpAndSettle();
    expect(loads, 4);
  });

  testWidgets('loading shows nothing at first, then one quiet line, never a turning circle', (tester) async {
    final never = Completer<int>();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: Scaffold(
          body: Loader<int>(load: () => never.future, builder: (context, data) => Text('$data')),
        ),
      ),
    );
    expect(find.byType(Text), findsNothing);
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('One moment'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('a whole page without internet says so under the same heading, with Try again at the bottom', (
    tester,
  ) async {
    await tester.show(
      Scaffold(
        body: Loader<int>(load: () async => throw const _NoInternet(), builder: (_, _) => const SizedBox()),
      ),
    );
    expect(find.widgetWithText(Headline, 'That did not load'), findsOneWidget);
    expect(find.text('You are not connected to the internet.'), findsOneWidget);
    expect(find.text('Your workouts are safe on this phone.'), findsOneWidget);
    final button = find.widgetWithText(BigButton, 'Try again');
    expect(tester.getBottomLeft(button).dy, tester.view.physicalSize.height - 16);
    // As one part of a longer page it stays one line and a quiet word.
    await tester.show(
      Scaffold(
        body: ListView(
          children: [
            Loader<int>(part: true, load: () async => throw const _NoInternet(), builder: (_, _) => const SizedBox()),
          ],
        ),
      ),
    );
    expect(find.text('You are not connected to the internet.'), findsOneWidget);
    expect(find.text('That did not load'), findsNothing);
  });

  testWidgets('a whole page that did not load has Try again at the bottom, a part of one under it', (tester) async {
    Widget broken() => Loader<int>(load: () async => throw StateError('x'), builder: (_, _) => const SizedBox());
    await tester.show(Scaffold(body: broken()));
    double bottom() => tester.getBottomLeft(find.widgetWithText(BigButton, 'Try again')).dy;
    final screen = tester.view.physicalSize.height;
    expect(bottom(), screen - 16);
    await tester.show(Scaffold(body: ListView(children: [broken(), const Text('more')])));
    final under = tester.getTopLeft(find.widgetWithText(BigButton, 'Try again')).dy;
    expect(under - tester.getBottomLeft(find.text('Your workouts are safe on this phone.')).dy, lessThan(32));
    await tester.show(Scaffold(body: broken()), textScale: 2);
    tester.view.physicalSize = const Size(320, 320);
    await tester.answer();
    expect(tester.takeException(), isNull);
  });

  for (final dark in [true, false]) {
    testWidgets('all of them fit 320 px at 200% (dark: $dark)', (tester) async {
      Future<void> fits(Future<Object?> Function(BuildContext) open) async {
        await page(tester, open, scale: 2, dark: dark, size: const Size(320, 568));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }

      await fits(delete);
      await fits((c) => askName(c, title: 'Name of the week', name: 'Mine'));
      await fits((c) async {
        showNote(ScaffoldMessenger.of(c), 'Back again: 142 workouts, 3 plans and 12 body weights', undo: () {});
        return null;
      });
      await tester.show(
        Scaffold(
          body: Loader<int>(load: () async => throw StateError('no'), builder: (_, _) => const SizedBox()),
        ),
        textScale: 2,
        dark: dark,
      );
      tester.view.physicalSize = const Size(320, 568);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}

class _NoInternet implements Plain {
  const _NoInternet();
  @override
  String get sentence => 'You are not connected to the internet.';
}
