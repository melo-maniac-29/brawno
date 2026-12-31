/// The one scene of the app: a sky, a sun with its bands, three hills, or a night of stars.
library;

import 'dart:math';

import 'package:fit_app/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

/// The time of day. A day to come, a rest between sets, a day done, and the night of one's year.
enum Time { day, rest, done, night }

/// The scene behind [child]. The child says how large it is; the hills keep [hills] of it free below
/// the words only if the child leaves that room.
class Scene extends StatelessWidget {
  const Scene(this.time, {super.key, this.progress = 1, this.stars = 0, this.child});
  final Time time;

  /// Of a rest, what is left: the sun stands high at 1 and is behind the hills at 0.
  final double progress;

  /// One for each workout, at night.
  final int stars;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return CustomPaint(
      painter: ScenePainter(time, _colours(time, dark), c.bg, progress: progress, stars: stars),
      child: child ?? const SizedBox.expand(),
    );
  }
}

SkyColors _colours(Time time, bool dark) => switch (time) {
  Time.night => Skies.night,
  Time.rest => Skies.dusk,
  _ when dark => Skies.dusk,
  Time.day => Skies.day,
  Time.done => Skies.done,
};

class ScenePainter extends CustomPainter {
  const ScenePainter(this.time, this.colors, this.ground, {this.progress = 1, this.stars = 0});
  final Time time;
  final SkyColors colors;
  final Color ground;
  final double progress;
  final int stars;

  /// Where the sun stands, and how large it is.
  static (Offset, double) sun(Time time, Size size, double progress) {
    if (time == Time.rest) {
      final left = progress.clamp(0.0, 1.0);
      return (Offset(size.width / 2, size.height * (0.86 - 0.28 * left)), min(size.width * 0.3, size.height * 0.16));
    }
    final radius = min(size.width * 0.18, size.height * 0.22);
    return (Offset(size.width * (time == Time.done ? 0.76 : 0.64), size.height * 0.4), radius);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..drawRect(Offset.zero & size, paint..color = colors.sky);
    if (time == Time.night) {
      _night(canvas, size, paint);
    } else {
      final (centre, radius) = sun(time, size, progress);
      final unit = radius / 65;
      canvas
        ..drawCircle(centre, radius + 104 * unit, paint..color = colors.outer)
        ..drawCircle(centre, radius + 46 * unit, paint..color = colors.inner)
        ..drawCircle(centre, radius, paint..color = colors.sun);
      final high = size.height * (time == Time.rest ? 0.48 : 0.3);
      canvas
        ..translate(0, size.height - high)
        ..scale(size.width / 1440, high / 420)
        ..drawPath(_far, paint..color = colors.far)
        ..drawPath(_middle, paint..color = colors.middle)
        // The nearest hill is the page itself; a pixel more, so no seam shows.
        ..drawPath(_near, paint..color = time == Time.rest ? colors.near : ground)
        ..drawRect(const Rect.fromLTWH(0, 418, 1440, 6), paint);
    }
    canvas.restore();
  }

  /// The same places every time, so a star stays where it was.
  void _night(Canvas canvas, Size size, Paint paint) {
    var seed = 7;
    double next() => (seed = seed * 16807 % 2147483647) / 2147483647;
    for (var i = 0; i < min(stars, 400); i++) {
      final at = Offset(next() * size.width, next() * size.height);
      final k = next();
      paint.color = k > 0.55
          ? colors.sun
          : k > 0.25
          ? colors.inner
          : colors.outer;
      canvas.drawCircle(at, 1.2 + k * k * 2.2, paint);
    }
  }

  @override
  bool shouldRepaint(ScenePainter old) =>
      old.time != time ||
      old.colors != colors ||
      old.ground != ground ||
      old.progress != progress ||
      old.stars != stars;
}

Path _hill(double from, List<double> curves) {
  final path = Path()..moveTo(0, from);
  for (var i = 0; i < curves.length; i += 6) {
    path.cubicTo(curves[i], curves[i + 1], curves[i + 2], curves[i + 3], curves[i + 4], curves[i + 5]);
  }
  return path
    ..lineTo(1440, 420)
    ..lineTo(0, 420)
    ..close();
}

// The three hills of the drawing, on 1440 by 420.
final _far = _hill(210, const [
  110, 190, 170, 130, 270, 140, 370, 150, 430, 220, 540, 190, 650, 160, 700, 70, 820, 80, //
  940, 90, 970, 180, 1080, 170, 1190, 160, 1270, 60, 1440, 50,
]);
final _middle = _hill(300, const [
  120, 280, 190, 210, 300, 220, 410, 230, 470, 300, 590, 280, 710, 260, 780, 170, 900, 180, //
  1020, 190, 1070, 270, 1180, 260, 1290, 250, 1330, 200, 1440, 190,
]);
final _near = _hill(350, const [
  160, 360, 250, 290, 400, 300, 550, 310, 630, 360, 780, 340, 930, 320, 1000, 270, 1140, 280, //
  1280, 290, 1340, 320, 1440, 300,
]);
