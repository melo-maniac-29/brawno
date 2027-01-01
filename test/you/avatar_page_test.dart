import 'package:fit_app/ui/face.dart';
import 'package:fit_app/you/avatar_page.dart';

import 'dart:ui' show Tristate;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support.dart';

void main() {
  String? used;
  var closed = false;

  Future<void> open(WidgetTester tester, String code, {double textScale = 1}) async {
    used = null;
    closed = false;
    await tester.show(
      Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            used = await Navigator.push(context, MaterialPageRoute<String>(builder: (_) => AvatarPage(code)));
            closed = true;
          },
          child: const Text('open'),
        ),
      ),
      textScale: textScale,
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Finder choice(String name) => find.bySemanticsLabel(RegExp('^$name(, chosen)?\$'));

  Future<void> hit(WidgetTester tester, Finder found) async {
    await tester.scrollUntilVisible(found, 100, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(found);
    await tester.pumpAndSettle();
    await tester.tap(found);
    await tester.pumpAndSettle();
  }

  /// The large picture's code.
  Face shown(WidgetTester tester) =>
      Face.parse(tester.widgetList<FacePicture>(find.byType(FacePicture)).firstWhere((f) => f.size == 184).code);

  testWidgets('every tap shows at once, and "Use this" gives the code', (tester) async {
    await open(tester, '');
    expect(shown(tester).of(FacePart.skin), 4, reason: 'no one starts as the palest');
    await hit(tester, choice('dark brown'));
    expect(shown(tester).of(FacePart.skin), 8);
    await hit(tester, choice('Broad'));
    await hit(tester, find.text('Hair'));
    await hit(tester, choice('blond'));
    await hit(tester, choice('Locs'));
    await hit(tester, find.text('Head'));
    await hit(tester, choice('Hijab'));
    await hit(tester, choice('mustard'));
    await hit(tester, find.text('Glasses'));
    await hit(tester, choice('Round'));
    await hit(tester, choice('Hearing aid'));
    await hit(tester, find.text('Top'));
    await hit(tester, choice('Vest'));
    await hit(tester, choice('green'));
    final face = shown(tester);
    await hit(tester, find.text('Use this'));
    expect(used, face.code);
    expect(
      [for (final part in FacePart.values) part.names[face.of(part)]],
      ['Broad', 'dark brown', 'Locs', 'blond', 'No beard', 'Round', 'Hijab', 'mustard', 'Vest', 'green', 'Hearing aid'],
    );
  });

  testWidgets('a pale colour has a line round it on a light page', (tester) async {
    await tester.show(const AvatarPage(''), dark: false);
    await hit(tester, find.text('Top'));
    ShapeBorder swatch(String name) => tester
        .widgetList<Container>(find.descendant(of: choice(name), matching: find.byType(Container)))
        .map((c) => (c.decoration as ShapeDecoration?)?.shape)
        .nonNulls
        .single;
    expect((swatch('white') as dynamic).side, isNot(BorderSide.none));
    expect((swatch('navy') as dynamic).side, BorderSide.none);
  });

  testWidgets('leaving keeps the old one', (tester) async {
    await open(tester, const Face().code);
    await hit(tester, choice('tan'));
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect((closed, used), (true, null));
  });

  testWidgets('"Surprise me" changes the hair and clothes and leaves the person as they are', (tester) async {
    final mine = const Face()
        .pick(FacePart.shape, 1)
        .pick(FacePart.skin, 7)
        .pick(FacePart.beard, 3)
        .pick(FacePart.covering, 2)
        .pick(FacePart.aid, 1);
    await open(tester, mine.code);
    final seen = <String>{};
    for (var i = 0; i < 5; i++) {
      await tester.tap(find.text('Surprise me'));
      await tester.pumpAndSettle();
      final now = shown(tester);
      seen.add(now.code);
      for (final part in [FacePart.shape, FacePart.skin, FacePart.beard, FacePart.covering, FacePart.aid]) {
        expect(now.of(part), mine.of(part), reason: part.name);
      }
    }
    expect(seen.length, greaterThan(2));
  });

  testWidgets('a screen reader hears the picture, the part, the colour and the kind, and what is chosen', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await open(tester, '');
    for (final label in ['Your avatar', 'Skin', 'medium, chosen', 'dark brown', 'Narrow, chosen', 'Broad']) {
      expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
    }
    expect(tester.getSemantics(find.bySemanticsLabel('Skin')).flagsCollection.isSelected, Tristate.isTrue);
    semantics.dispose();
  });

  testWidgets('nothing overflows at 320 wide with text at 200%', (tester) async {
    await open(tester, '', textScale: 2);
    tester.view.physicalSize = const Size(320, 568);
    await tester.pumpAndSettle();
    for (final tab in ['Skin', 'Hair', 'Beard', 'Head', 'Glasses', 'Top']) {
      await hit(tester, find.text(tab));
      for (final way in [-3000.0, 6000.0]) {
        await tester.drag(find.byType(Scrollable).first, Offset(0, way));
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull, reason: tab);
    }
  });
}
