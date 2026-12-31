/// The one scene of the app: a sky, a sun with its bands, three hills, or a night of stars.
///
/// - [Scene] paints behind its child, which says how large it is. [Time] picks the colours ([Skies]).
/// - By day and when done the sun stands only where [Scene.space] keeps the words away, so words
///   never cross it. At a rest the sun sinks with [Scene.progress] and the digits stand inside it.
/// - [UnderStatusBar] carries the sky up behind the status bar of a page that begins with a scene.
library;

import 'dart:math';

import 'package:fit_app/ui/theme.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// [child] below a strip of the sky that the status bar stands on, with icons that can be seen on it.
class UnderStatusBar extends StatelessWidget {
  const UnderStatusBar(this.sky, {super.key, required this.child});
  final Color sky;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = sky.computeLuminance() < 0.18;
    return AnnotatedRegion(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarBrightness: dark ? Brightness.dark : Brightness.light,
        statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ColoredBox(
            color: sky,
            child: SizedBox(height: MediaQuery.paddingOf(context).top),
          ),
          Expanded(
            child: MediaQuery.removePadding(context: context, removeTop: true, child: child),
          ),
        ],
      ),
    );
  }
}

/// Dark in both themes, so the status bar's icons are light: the first pages.
class Night extends StatelessWidget {
  const Night({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Theme(
    data: AppTheme.dark,
    child: AnnotatedRegion(
      value: SystemUiOverlayStyle.light,
      child: Material(color: AppColors.dark.bg, child: child),
    ),
  );
}

/// The night before the first workout, behind the top of a first page from the edge of the screen.
/// [x], [y] and [radius] are parts of the width, the height and the width again.
class FirstSky extends StatelessWidget {
  const FirstSky({super.key, required this.height, required this.x, required this.y, required this.radius});
  final double height, x, y, radius;

  @override
  Widget build(BuildContext context) => Positioned(
    top: 0,
    left: 0,
    right: 0,
    height: height,
    child: LayoutBuilder(
      builder: (context, size) => CustomPaint(
        painter: ScenePainter(
          Time.day,
          Skies.of(context, Time.day),
          context.colors.bg,
          at: (Offset(size.maxWidth * x, size.maxHeight * y), size.maxWidth * radius),
          hills: size.maxHeight * 0.36,
        ),
      ),
    ),
  );
}

/// The scene behind [child]. The child says how large it is; the hills keep [hills] of it free below
/// the words only if the child leaves that room.
class Scene extends StatelessWidget {
  const Scene(this.time, {super.key, this.progress = 1, this.stars = 0, this.space, this.hills, this.child});
  final Time time;

  /// Of a rest, what is left: the sun stands high at 1 and is behind the hills at 0.
  final double progress;

  /// One for each workout, at night.
  final int stars;

  /// By day and when done, the height left clear of words for the sun; no sun without it.
  final double? space;

  /// At night, how high the hills stand; none at 0, for a band of stars alone.
  final double? hills;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final sky = Skies.of(context, time);
    // Words on a sky take the ink that can be read there: black on orange, also in the dark theme.
    final onSky = sky.sky.computeLuminance() > 0.18 ? AppTheme.light : AppTheme.dark;
    return CustomPaint(
      painter: ScenePainter(time, sky, context.colors.bg, progress: progress, stars: stars, space: space, hills: hills),
      child: child == null
          ? const SizedBox.expand()
          : Theme(
              data: onSky,
              child: Material(type: MaterialType.transparency, child: child),
            ),
    );
  }
}

class ScenePainter extends CustomPainter {
  const ScenePainter(
    this.time,
    this.colors,
    this.ground, {
    this.progress = 1,
    this.stars = 0,
    this.space,
    this.at,
    this.hills,
  });

  /// Where a first page puts its sun, and how large; its bands are then the wide ones.
  final (Offset, double)? at;

  /// How high the hills stand, where not as usual; none at 0, for a band of stars alone.
  final double? hills;
  final Time time;
  final SkyColors colors;
  final Color ground;
  final double progress;
  final int stars;
  final double? space;

  /// Under the week, where the room for the sun begins.
  static const top = 84.0;

  /// Where the sun stands, and how large it is.
  static (Offset, double) sun(Time time, Size size, double progress, [double? space, bool dark = false]) {
    if (time == Time.rest) {
      final left = progress.clamp(0.0, 1.0);
      return (Offset(size.width / 2, size.height * (0.54 - 0.12 * left)), min(size.width * 0.3, size.height * 0.21));
    }
    final high = space ?? 0;
    // By day a large one stands at the right, its foot behind the first line of the name.
    if (time == Time.day && space != null) {
      // Light words cannot cross an orange sun, so on a dark sky it stays above the name.
      if (dark) {
        final radius = min(66.0, high / 2 - 2);
        return (Offset(size.width - 30 - radius, top + radius), radius);
      }
      final radius = (size.width * 0.17).clamp(52.0, 66.0);
      return (Offset(size.width - 30 - radius, top + high - 10), radius);
    }
    // The outer band reaches 1.5 of the radius: the whole of it stays in the room.
    final radius = min(size.width * 0.2, high / 3);
    return (Offset(size.width * 0.72, top + high / 2), radius);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    canvas
      ..save()
      // Not smoothed: two scenes one below the other would show a seam.
      ..clipRect(Offset.zero & size, doAntiAlias: false)
      ..drawRect(
        Offset.zero & size,
        Paint()
          ..color = colors.sky
          ..isAntiAlias = false,
      );
    if (time == Time.night) {
      _night(canvas, size, paint);
    } else {
      final (centre, radius) = at ?? sun(time, size, progress, space, colors.sky.computeLuminance() < 0.18);
      final rest = time == Time.rest || at != null;
      canvas
        ..drawCircle(centre, radius * (rest ? 1.9 : 1.5), paint..color = colors.outer)
        ..drawCircle(centre, radius * (rest ? 1.42 : 1.25), paint..color = colors.inner)
        ..drawCircle(centre, radius, paint..color = colors.sun);
      // Under the sky the hills stay low, however tall the sky is.
      final high = hills ?? (time == Time.rest ? size.height * 0.4 : min(size.height * 0.3, 96.0));
      _hills(canvas, size, paint, high);
    }
    canvas.restore();
  }

  /// The same places every time, so a star stays where it was.
  void _night(Canvas canvas, Size size, Paint paint) {
    var seed = 1234567;
    double next() => (seed = seed * 16807 % 2147483647) / 2147483647;
    for (var i = 0; i < min(stars, 400); i++) {
      final x = next(), y = next(), k = next();
      // Whole inside the sky, also at its edges.
      // Few are larger, so that the sky is not empty.
      final radius = stars <= 10 ? 6 + k * k * 5 : 2 + k * k * 2;
      final at = Offset(radius + x * (size.width - 2 * radius), radius + 4 + y * (size.height - 2 * radius - 4));
      paint.color = k > 0.55
          ? colors.sun
          : k > 0.25
          ? colors.inner
          : colors.outer;
      canvas.drawCircle(at, radius, paint);
    }
    final high = hills ?? min(size.height * 0.3, 80);
    if (high > 0) _hills(canvas, size, paint, high);
  }

  void _hills(Canvas canvas, Size size, Paint paint, double high) {
    canvas
      ..translate(0, size.height - high)
      ..scale(size.width / 1440, high / 420)
      ..drawPath(_far, paint..color = colors.far)
      ..drawPath(_middle, paint..color = colors.middle)
      // The nearest hill is the page itself; a pixel more, so no seam shows.
      ..drawPath(_near, paint..color = time == Time.rest ? colors.near : ground)
      ..drawRect(const Rect.fromLTWH(0, 390, 1440, 34), paint);
  }

  @override
  bool shouldRepaint(ScenePainter old) =>
      old.time != time ||
      old.colors != colors ||
      old.ground != ground ||
      old.progress != progress ||
      old.stars != stars ||
      old.space != space ||
      old.at != at ||
      old.hills != hills;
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

// The three hills of the drawing, on 1440 by 420: long and gentle, as in the name's o.
final _far = _hill(170, const [
  200,
  20,
  420,
  40,
  640,
  150,
  860,
  260,
  1000,
  260,
  1200,
  160,
  1300,
  110,
  1380,
  120,
  1440,
  150,
]);
final _middle = _hill(290, const [
  180,
  170,
  380,
  180,
  620,
  240,
  860,
  300,
  960,
  250,
  1120,
  200,
  1280,
  150,
  1360,
  170,
  1440,
  230,
]);
final _near = _hill(370, const [240, 300, 520, 350, 800, 345, 1080, 340, 1260, 320, 1440, 300]);
