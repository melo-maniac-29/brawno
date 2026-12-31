// The scene: the sun sinks as a rest passes, and words on it can be read.
import 'dart:ui' as ui;

import 'package:fit_app/ui/scene.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

double _ratio(Color a, Color b) {
  final x = a.computeLuminance() + 0.05, y = b.computeLuminance() + 0.05;
  return x > y ? x / y : y / x;
}

void main() {
  testWidgets('every time of day paints, also in no room', (tester) async {
    for (final time in Time.values) {
      for (final size in const [Size(360, 300), Size(320, 90), Size.zero]) {
        for (final theme in [AppTheme.light, AppTheme.dark]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Center(
                child: SizedBox.fromSize(size: size, child: Scene(time, progress: 0.5, stars: 900)),
              ),
            ),
          );
          expect(tester.takeException(), isNull, reason: '$time $size');
        }
      }
    }
  });

  test('at a rest the sun goes down with the time, and nothing else repaints', () {
    const size = Size(360, 780);
    final heights = [
      for (final left in [1.0, 0.5, 0.0]) ScenePainter.sun(Time.rest, size, left).$1.dy,
    ];
    expect(heights, [...heights]..sort());
    const a = ScenePainter(Time.rest, Skies.dusk, Color(0xff0c0b0b), progress: 0.5);
    expect(a.shouldRepaint(const ScenePainter(Time.rest, Skies.dusk, Color(0xff0c0b0b), progress: 0.5)), isFalse);
    expect(a.shouldRepaint(const ScenePainter(Time.rest, Skies.dusk, Color(0xff0c0b0b), progress: 0.4)), isTrue);
  });

  testWidgets('a rest begins with the sun clear of the hills and ends with it behind them', (tester) async {
    const size = Size(390, 560);
    for (final (left, shows) in [(1.0, true), (0.0, false)]) {
      final (centre, radius) = ScenePainter.sun(Time.rest, size, left);
      final pixels = await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        ScenePainter(Time.rest, Skies.dusk, const Color(0xff0c0b0b), progress: left).paint(Canvas(recorder), size);
        final image = await recorder.endRecording().toImage(size.width.toInt(), size.height.toInt());
        return (await image.toByteData())!;
      });
      // Near the foot of the sun.
      final at = ((centre.dy + radius * 0.9).floor() * size.width.toInt() + centre.dx.floor()) * 4;
      final there = Color.fromARGB(255, pixels!.getUint8(at), pixels.getUint8(at + 1), pixels.getUint8(at + 2));
      expect(there == Skies.dusk.sun, shows, reason: 'at $left: $there');
    }
  });

  test('words on a sky can be read, also where a band of the sun runs under them', () {
    const night = Color(0xff0c0b0b), pale = Color(0xfff6f3f1);
    for (final (words, sky) in [(night, Skies.day), (night, Skies.done), (pale, Skies.dusk)]) {
      for (final under in [sky.sky, sky.inner, sky.outer]) {
        expect(_ratio(words, under), greaterThanOrEqualTo(4.5), reason: '$words on $under');
      }
    }
    expect(_ratio(pale, Skies.night.sky), greaterThanOrEqualTo(4.5));
  });
}
