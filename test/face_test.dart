import 'package:fit_app/ui/face.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('every part, under every covering, on both shapes, draws at 32 and at 184', (tester) async {
    final codes = <String>[
      for (var shape = 0; shape < FacePart.shape.names.length; shape++)
        for (var covering = 0; covering < FacePart.covering.names.length; covering++)
          for (final part in FacePart.values)
            for (var i = 0; i < part.names.length; i++)
              const Face().pick(FacePart.shape, shape).pick(FacePart.covering, covering).pick(part, i).code,
    ];
    final assets = {
      for (final code in codes)
        for (final layer in Face.parse(code).layers) ?layer.asset,
    };
    expect(assets, hasLength(70), reason: 'every picture is used');
    await tester.runAsync(() async {
      for (final asset in assets) {
        expect((await rootBundle.load(asset)).lengthInBytes, greaterThan(0), reason: asset);
      }
    });
    for (final size in [32.0, 184.0]) {
      for (var i = 0; i < codes.length; i += 37) {
        await tester.pumpWidget(
          MaterialApp(
            home: Center(child: FacePicture(codes[i], size: size)),
          ),
        );
        await tester.runAsync(() async {
          for (final image in tester.widgetList<Image>(find.byType(Image))) {
            await precacheImage(image.image, tester.element(find.byType(FacePicture)), onError: (e, _) => throw e);
          }
        });
        await tester.pump();
        expect(tester.takeException(), isNull, reason: codes[i]);
        expect(tester.getSize(find.byType(FacePicture)), Size.square(size));
      }
    }
  });

  test('a code says eleven choices, and an unknown or missing letter is the first one', () {
    const code = 'a1baaaaaaaaaa';
    expect(Face.parse(code).code, code);
    expect(Face.parse(code).of(FacePart.shape), 1);
    final odd = Face.parse('a1zz!');
    expect([for (final part in FacePart.values) odd.of(part)], everyElement(0));
    expect(Face.parse('').code, const Face().code);
    expect(Face.parse('b9bbbbbbbbbbb').code, const Face().code, reason: 'another kind of code');
    expect(const Face().code, matches(RegExp(r'^a1[a-z]{11}$')), reason: 'what the service takes');
  });

  test('a hijab, a turban, a cap or a beanie hides the hair, and glasses lie over a hijab', () {
    List<String> parts(Face face) => [
      for (final layer in face.layers) layer.asset?.split('/').last.replaceAll('.webp', '') ?? 'eyes and mouth',
    ];
    var face = const Face().pick(FacePart.beard, 3).pick(FacePart.glasses, 1).pick(FacePart.aid, 1);
    expect(parts(face), ['a-skin', 'a-tee', 'a-aid', 'eyes and mouth', 'a-b-full', 'a-round', 'a-h-short']);
    for (final (i, name) in ['hijab', 'turban', 'cap', 'beanie', 'kippah', 'band'].indexed) {
      final drawn = parts(face.pick(FacePart.covering, i + 1));
      expect(drawn, contains('a-c-$name'));
      expect(drawn.contains('a-h-short'), name == 'kippah' || name == 'band', reason: name);
      if (name == 'hijab') expect(drawn.last, 'a-round');
    }
    face = face.pick(FacePart.hair, FacePart.hair.names.indexOf('No hair'));
    expect(parts(face).where((p) => p.startsWith('a-h-')), isEmpty);
  });

  test('someone without a drawn face has one worked out from the account, the same on every phone', () {
    const examples = {
      'a0000000000000000000000000000000': 'a1bgldaaaabda',
      'b0000000000000000000000000000001': 'a1acobaaaabda',
      'b0000000000000000000000000000002': 'a1bgncaaaaaaa',
      '': 'a1abjcaaaaaga',
    };
    for (final MapEntry(:key, :value) in examples.entries) {
      expect(readyFace(key), value, reason: key);
    }
  });

  test('a ready face wears warm colours, and nothing is guessed about a person', () {
    final seen = <String>{};
    for (var i = 0; i < 500; i++) {
      final face = Face.parse(readyFace('account $i'));
      seen.add(face.code);
      expect([0, 3, 6], contains(face.of(FacePart.topColour)));
      expect([FacePart.covering, FacePart.aid].map(face.of), everyElement(0));
      expect(FacePart.hair.names[face.of(FacePart.hair)], isNot(anyOf('No hair', 'Receding', 'Thin on top')));
    }
    expect(seen.length, greaterThan(400));
  });
}
