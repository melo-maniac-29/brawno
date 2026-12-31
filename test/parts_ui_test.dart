import 'dart:ui' as ui;

import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fonts.dart';

extension on WidgetTester {
  /// [child] in a page of [width] with the margin of the design.
  Future<void> put(Widget child, {double width = 360, double textScale = 1, bool still = false}) async {
    view
      ..physicalSize = Size(width, 780)
      ..devicePixelRatio = 1;
    addTearDown(view.reset);
    await pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: MediaQuery(
          data: MediaQueryData(
            size: Size(width, 780),
            textScaler: TextScaler.linear(textScale),
            disableAnimations: still,
          ),
          child: RepaintBoundary(
            child: Scaffold(
              body: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [child]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The column of the first pixel that is not the page, as far down as [finder] reaches.
  Future<int> inkLeft(Finder finder) async {
    final area = getRect(finder);
    final boundary = renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).last);
    return (await runAsync(() async {
      final image = await boundary.toImage();
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      final page = bytes.getUint32(0);
      for (var x = 0; x < image.width; x++) {
        for (var y = area.top.floor(); y < area.bottom.ceil(); y++) {
          if (bytes.getUint32((y * image.width + x) * 4) != page) return x;
        }
      }
      return -1;
    }))!;
  }
}

void main() {
  useAppFonts();

  testWidgets('large words begin on the margin, also a 1', (tester) async {
    for (final (words, style) in [
      ('1:30', AppType.time),
      ('0:41', AppType.time),
      ('47.5', AppType.number(4)),
      ('10', AppType.number(2)),
      ('8', AppType.number(1)),
      ('Rest', AppType.word),
      ('Done', AppType.word),
      ('Lat pulldown', AppType.exercise),
    ]) {
      await tester.put(Headline(words, style));
      expect(await tester.inkLeft(find.text(words)), closeTo(24, 1), reason: words);
    }
  });

  testWidgets('a long name gets smaller instead of breaking a word', (tester) async {
    const name = 'Chest, shoulders and triceps';
    for (final scale in [1.0, 2.0]) {
      await tester.put(Headline(name, AppType.day, header: true), width: 320, textScale: scale);
      expect(tester.takeException(), isNull);
      final paragraph = tester.renderObject<RenderParagraph>(find.text(name));
      for (final word in name.split(' ')) {
        final from = name.indexOf(word);
        final boxes = paragraph.getBoxesForSelection(TextSelection(baseOffset: from, extentOffset: from + word.length));
        expect({for (final box in boxes) box.top}, hasLength(1), reason: '$word at $scale');
      }
      expect(tester.getRect(find.text(name)).right, lessThanOrEqualTo(296.5));
    }
  });

  testWidgets('a number at the end of a name does not stand alone on a line', (tester) async {
    await tester.put(Headline('Full body 1', AppType.day));
    final words = find.descendant(of: find.byType(Headline), matching: find.byType(RichText));
    final paragraph = tester.renderObject<RenderParagraph>(words);
    double top(int at) =>
        paragraph.getBoxesForSelection(TextSelection(baseOffset: at, extentOffset: at + 1)).single.top;
    expect(top('Full body '.length), top('Full '.length));
    expect(find.bySemanticsLabel('Full body 1'), findsOneWidget);
  });

  testWidgets('large letters grow by a fifth at most, the others with the phone', (tester) async {
    await tester.put(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Headline('Rest', AppType.word),
          Text('row', style: AppType.list),
        ],
      ),
      textScale: 2,
    );
    expect(tester.renderObject<RenderParagraph>(find.text('Rest')).textScaler.scale(104), closeTo(124.8, 0.01));
    expect(tester.getSize(find.text('row')).height, closeTo(17 * 1.25 * 2, 1));
  });

  testWidgets('every target is at least 48', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.put(
      Column(
        children: [
          BigButton('Main button', () {}),
          BigButton('Second button', () {}, kind: BigKind.second),
          Wrap(spacing: 32, children: [QuietAction('How to', () {}), QuietAction('No', () {})]),
          Row(children: [StepButton(Glyphs.minus, 'Less kg', () {}), StepButton(Glyphs.plus, 'More kg', () {})]),
          DayBars([
            (day: 'Monday', done: true, today: false),
            (day: 'Friday', done: false, today: false),
          ], onTap: () {}),
        ],
      ),
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    expect(tester.getSize(find.byType(BigButton).first).height, 64);
    expect(tester.getSize(find.byType(StepButton).first), const Size(60, 60));
    expect(find.bySemanticsLabel('This week, Monday done, Friday to do'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('day bars name their days in one letter where three have no room', (tester) async {
    final semantics = tester.ensureSemantics();
    const names = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    final week = [for (final day in names) (day: day, done: false, today: day == 'Thursday')];
    await tester.put(DayBars(week, onTap: null), width: 320, textScale: 2);
    expect(find.text('M'), findsOneWidget);
    expect(find.text('W'), findsOneWidget);
    expect(find.text('Mon'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('^This week, Monday to do, .*Sunday to do\$')), findsOneWidget);
    await tester.put(DayBars(week.sublist(0, 3), onTap: null), width: 320, textScale: 2);
    expect(find.text('Wed'), findsOneWidget);
    await tester.put(DayBars(week, onTap: null));
    expect(find.text('Wed'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('holding a step button repeats it', (tester) async {
    var steps = 0;
    await tester.put(StepButton(Glyphs.plus, 'More', () => steps++));
    await tester.tap(find.byType(StepButton));
    expect(steps, 1);
    final held = await tester.startGesture(tester.getCenter(find.byType(StepButton)));
    await tester.pump(const Duration(milliseconds: 399));
    expect(steps, 1);
    await tester.pump(const Duration(seconds: 1));
    expect(steps, 9, reason: 'at once after 400 ms, then 8 a second');
    await held.up();
    await tester.pump(const Duration(seconds: 1));
    expect(steps, 9, reason: 'letting go after a hold does not add one');
  });

  testWidgets('ten set marks stay one row on a narrow phone', (tester) async {
    await tester.put(
      SetMarks([for (var i = 0; i < 10; i++) (warmup: i == 0, done: i < 3, current: i == 3)]),
      width: 320,
    );
    expect(tester.takeException(), isNull);
    final marks = find.byType(SetMark);
    expect(marks, findsNWidgets(10));
    expect({for (var i = 0; i < 10; i++) tester.getTopLeft(marks.at(i)).dy}, hasLength(1));
    expect(tester.getRect(marks.last).right, lessThanOrEqualTo(296));
    expect(tester.getSize(marks.at(1)).height, 10);
    expect(tester.getSize(marks.at(0)).width, closeTo(tester.getSize(marks.at(1)).width / 2, 0.1));
  });

  testWidgets('marks are 44 wide where there is room, a warm-up set 22', (tester) async {
    await tester.put(
      const SetMarks([(warmup: true, done: true, current: false), (warmup: false, done: false, current: true)]),
    );
    expect(tester.getSize(find.byType(SetMark).first), const Size(22, 10));
    expect(tester.getSize(find.byType(SetMark).last), const Size(44, 10));
    expect(tester.getTopLeft(find.byType(SetMark).last).dx - tester.getTopRight(find.byType(SetMark).first).dx, 5);
  });
}
