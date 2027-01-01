// The three rooms: white at home, black while training, orange when it is done.
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/shapes.dart';
import 'package:fit_app/ui/sheet.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fonts.dart';

double _ratio(Color a, Color b) {
  final x = a.computeLuminance() + 0.05, y = b.computeLuminance() + 0.05;
  return x > y ? x / y : y / x;
}

extension on WidgetTester {
  Future<void> put(Widget home, {Size size = const Size(360, 780), double bottom = 0, bool still = false}) async {
    view
      ..physicalSize = size
      ..devicePixelRatio = 1
      ..viewPadding = FakeViewPadding(bottom: bottom)
      ..padding = FakeViewPadding(bottom: bottom);
    addTearDown(view.reset);
    platformDispatcher.accessibilityFeaturesTestValue = FakeAccessibilityFeatures(disableAnimations: still);
    addTearDown(platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpWidget(MaterialApp(theme: AppTheme.light, darkTheme: AppTheme.dark, home: home));
  }
}

void main() {
  useAppFonts();

  test('on orange every word is ink, and the button is ink with white words', () {
    const c = AppColors.done;
    expect(c.bg, AppColors.light.hot);
    expect({c.ink, c.dim, c.line, c.planned, c.mark, c.hot}, {AppColors.light.ink});
    expect(_ratio(c.ink, c.bg), greaterThanOrEqualTo(4.5));
    expect(_ratio(c.ink, c.up), greaterThanOrEqualTo(4.5), reason: 'a quiet button');
    expect(_ratio(c.onHot, c.hot), greaterThanOrEqualTo(4.5));
  });

  testWidgets('a room is black or orange whatever the phone is set to, and the bars follow it', (tester) async {
    for (final (room, colors, icons) in [
      (Room.training, AppColors.training, Brightness.light),
      (Room.done, AppColors.done, Brightness.dark),
    ]) {
      late AppColors seen;
      await tester.put(
        room(
          child: Builder(
            builder: (context) {
              seen = context.colors;
              return const Scaffold();
            },
          ),
        ),
      );
      expect(seen, colors);
      expect(tester.widget<Material>(find.byType(Material).first).color, colors.bg);
      final bars = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
        find.byWidgetPredicate((w) => w is AnnotatedRegion<SystemUiOverlayStyle>).last,
      );
      expect(bars.value.systemNavigationBarColor, colors.bg);
      expect(bars.value.statusBarIconBrightness, icons);
      expect(bars.value.systemNavigationBarIconBrightness, icons);
    }
  });

  testWidgets('the band goes from edge to edge and to the bottom of the screen', (tester) async {
    final semantics = tester.ensureSemantics();
    var taps = 0;
    await tester.put(
      Scaffold(
        body: const SizedBox.expand(),
        bottomNavigationBar: Band('Start', () => taps++, says: 'Start Back and biceps'),
      ),
      bottom: 24,
    );
    final band = tester.getRect(find.byType(Band));
    expect((band.left, band.right, band.bottom), (0, 360, 780));
    expect(band.height, greaterThanOrEqualTo(92 + 24));
    expect(tester.getRect(find.text('Start')).left, closeTo(24, 2));
    expect(tester.getRect(find.text('Start')).bottom, lessThanOrEqualTo(780 - 24), reason: 'clear of the gesture bar');
    expect(find.bySemanticsLabel('Start Back and biceps'), findsOneWidget);
    // The whole band is the button, also its corner.
    await tester.tapAt(band.topRight + const Offset(-2, 2));
    expect(taps, 1);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    semantics.dispose();
  });

  for (final inset in [34.0, 48.0]) {
    testWidgets('on a page that keeps clear of the phone\'s bar, the band\'s colour still reaches the edge ($inset)', (
      tester,
    ) async {
      await tester.put(
        Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                const Expanded(child: SizedBox()),
                pageFoot(BigButton('Save', () {})),
              ],
            ),
          ),
        ),
        bottom: inset,
      );
      final band = tester.getRect(find.byType(Band));
      expect(band.bottom, 780 - inset, reason: 'the word stays clear of the bar');
      expect(
        find.byKey(const ValueKey('band ground')),
        paints..rect(rect: Rect.fromLTWH(0, 0, 360, band.height + inset)),
        reason: 'no strip of page colour under it',
      );
    });
  }

  testWidgets('a band that cannot be pressed is grey, and a long word gets smaller', (tester) async {
    await tester.put(
      const Scaffold(bottomNavigationBar: Band('Choose a weight first, then go on', null)),
      size: const Size(320, 568),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.textContaining('Choose')).right, lessThanOrEqualTo(320 - 24));
    expect(find.byKey(const ValueKey('band ground')), paints..rect(color: AppColors.light.up));
  });

  testWidgets('with large words a sheet\'s title grows with its rows; a page\'s large name grows only a little', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.put(
      Scaffold(
        body: Column(
          children: [
            SheetPage('Finish now?', [Text('Row', style: AppType.text)]),
            Headline('Legs', AppType.day),
          ],
        ),
      ),
    );
    expect(
      tester.getSize(find.text('Finish now?')).height,
      greaterThanOrEqualTo(tester.getSize(find.text('Row')).height),
    );
    expect(tester.getSize(find.text('Legs')).height, lessThan(56 * 1.3));
  });

  testWidgets('in a sheet the one main action is the band at its foot, and the other one is calm over it', (
    tester,
  ) async {
    Widget opens(bool takes) => Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => confirm(context, title: 'Start now?', action: 'Start', cancel: 'Not now', takes: takes),
          child: const Text('Open'),
        ),
      ),
    );
    await tester.put(opens(false));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final band = find.ancestor(of: find.text('Start'), matching: find.byType(Band));
    expect(band, findsOneWidget);
    expect(tester.getRect(band).width, 360);
    expect(tester.getRect(band).bottom, 780, reason: 'nothing under the band');
    expect(tester.getRect(find.text('Not now')).bottom, lessThanOrEqualTo(tester.getRect(band).top));
    expect(find.ancestor(of: find.text('Not now'), matching: find.byType(FilledButton)), findsNothing);

    // What takes something away is never the bright one.
    await tester.pump(Settle.time);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    await tester.put(opens(true));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(Band), findsNothing);
  });

  testWidgets('a button in a list is black, so that the band stays the one orange of the page', (tester) async {
    await tester.put(Scaffold(body: BigButton('Accept', () {}, kind: BigKind.values.byName('ink'))));
    final c = AppColors.light;
    final style = tester.widget<FilledButton>(find.byType(FilledButton)).style!;
    expect(style.backgroundColor!.resolve({}), c.ink);
    expect(style.foregroundColor!.resolve({}), c.bg);
  });

  testWidgets('a page with a main button at its foot has it as a band', (tester) async {
    await tester.put(
      SubPage(top: const PageHead(), foot: BigButton('Next', () {}), child: const SizedBox()),
      bottom: 16,
    );
    expect(find.byType(Band), findsOneWidget);
    expect(tester.getRect(find.byType(Band)).bottom, 780);
    expect(tester.getSize(find.byType(Band)).width, 360);
    // A quiet one stays a button inside the margin.
    await tester.put(
      SubPage(
        top: const PageHead(),
        foot: BigButton('Close', () {}, kind: BigKind.second),
        child: const SizedBox(),
      ),
    );
    expect(find.byType(Band), findsNothing);
    expect(tester.getSize(find.byType(BigButton)).width, 312);
  });

  testWidgets('on orange the logo is one colour, all dark: no sun to fade into the ground', (tester) async {
    const sky = Color(0xffff7a45);
    await tester.put(const Scaffold(body: Wordmark(height: 22)));
    expect(find.byType(CustomPaint).last, paints..rect(color: sky));
    await tester.put(
      Theme(
        data: AppTheme.done,
        child: const Scaffold(body: Wordmark(height: 22)),
      ),
    );
    expect(find.byType(CustomPaint).last, isNot(paints..rect(color: sky)));
    expect(find.byType(CustomPaint).last, paints..circle(color: AppColors.done.ink));
  });

  testWidgets('a figure stands on one line with its unit, and is said with it', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.put(
      const Scaffold(
        body: Figure('47.5', unit: 'kg', says: '47.5 kilos'),
      ),
    );
    final number = tester.getRect(find.text('47.5')), unit = tester.getRect(find.text('kg'));
    expect(unit.left - number.right, inInclusiveRange(0, 12), reason: 'no figure apart from its unit');
    expect(unit.bottom, lessThanOrEqualTo(number.bottom));
    expect(unit.top, greaterThan(number.center.dy));
    expect(find.bySemanticsLabel('47.5 kilos'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('today is an ink square in the week, with the page colour for its date', (tester) async {
    await tester.put(
      Scaffold(
        body: DayBars(
          const [(day: 'Monday', done: true, today: false), (day: 'Thursday', done: false, today: true)],
          from: DateTime(2026, 6, 1),
          onTap: null,
        ),
      ),
    );
    final square = tester.widget<DecoratedBox>(find.byKey(const ValueKey('today')));
    expect((square.decoration as BoxDecoration).color, AppColors.light.ink);
    expect(tester.getSize(find.byKey(const ValueKey('today'))), const Size(38, 38));
    expect(tester.widget<Text>(find.text('4')).style!.color, AppColors.light.bg);
  });

  testWidgets('going into a room changes the whole screen in one short move, or at once', (tester) async {
    for (final still in [false, true]) {
      await tester.put(const Scaffold(body: Text('home')), still: still);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.push(
        roomRoute<void>(
          (_) => const Room.training(child: Scaffold(body: Text('gym'))),
          from: AppColors.light.bg,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      // Half way the black covers the lower part of the screen, and the words of the room stand still.
      Rect covered() =>
          tester.widget<ClipRect>(find.byKey(const ValueKey('room cover'))).clipper!.getClip(const Size(360, 780));
      final cover = covered();
      expect(tester.getTopLeft(find.text('gym')), Offset.zero);
      if (still) {
        expect(cover.top, 0);
      } else {
        expect(cover.top, inExclusiveRange(0, 780));
        expect(cover.bottom, 780);
        await tester.pump(const Duration(milliseconds: 400));
        expect(covered().top, 0, reason: 'over in 0.4 s');
      }
      await tester.pumpAndSettle();
    }
  });
}
