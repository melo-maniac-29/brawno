/// The logo: the name in one thick round line, and its o a round window on the sunset. It keeps its own
/// colours, which nothing else in the app uses.
library;

import 'dart:math';

import 'package:fit_app/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

/// The name, as drawn in docs/design/logo/word-on-light.svg. Under 30 high its sunset is simpler.
class Wordmark extends StatelessWidget {
  const Wordmark({super.key, required this.height});
  final double height;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'brawno',
    image: true,
    child: CustomPaint(
      size: Size(height * 660 / 175, height),
      painter: _WordPainter(
        context.colors.ink,
        height < 30,
        // On the orange page the sun would fade into its ground: there the logo is one colour.
        ring: context.colors.bg == AppColors.done.bg,
      ),
    ),
  );
}

class _WordPainter extends CustomPainter {
  const _WordPainter(this.ink, this.small, {this.ring = false});
  final bool ring;
  final Color ink;
  final bool small;

  static Path _letters() {
    final p = Path();
    void line(double x, double from, double to) => p
      ..moveTo(x, from)
      ..lineTo(x, to);
    void ring(double x) => p.addOval(Rect.fromCircle(center: Offset(x, 110), radius: 41));
    line(15, 8, 110); // b
    ring(56);
    line(135, 69, 151); // r
    p
      ..moveTo(135, 108)
      ..cubicTo(135, 82, 147, 69, 165, 69);
    ring(228); // a
    line(269, 69, 151);
    // w, two cups.
    p
      ..moveTo(307, 69)
      ..lineTo(307, 120)
      ..arcTo(const Rect.fromLTRB(307, 89, 365, 151), pi, -pi, false)
      ..lineTo(365, 69)
      ..moveTo(365, 120)
      ..arcTo(const Rect.fromLTRB(365, 89, 423, 151), pi, -pi, false)
      ..lineTo(423, 69);
    line(461, 69, 151); // n
    p
      ..moveTo(461, 101)
      ..arcTo(const Rect.fromLTRB(461, 69, 521, 133), pi, pi, false)
      ..lineTo(521, 151);
    return p;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..scale(size.height / 175)
      ..translate(1, 8)
      ..drawPath(
        _letters(),
        Paint()
          ..color = ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = 30
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      )
      // The o, on its own square of 120 about the middle.
      ..translate(600, 110);
    if (ring) {
      // One colour: the o is a letter like the others.
      canvas.drawCircle(
        Offset.zero,
        41,
        Paint()
          ..color = ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = 30,
      );
      return;
    }
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: 56)));
    final paint = Paint();
    const sky = Color(0xffff7a45), glow = Color(0xffff8a2b), inner = Color(0xffffb45c), sun = Color(0xfffff0d9);
    const far = Color(0xfff0522b), middle = Color(0xff262423), near = Color(0xff1a1918);
    void disc(Offset at, double r, Color color) => canvas.drawCircle(at, r, paint..color = color);
    void hill(Path path, Color color) => canvas.drawPath(
      path
        ..lineTo(60, 60)
        ..lineTo(-60, 60)
        ..close(),
      paint..color = color,
    );
    canvas.drawRect(const Rect.fromLTWH(-60, -60, 120, 120), paint..color = sky);
    if (small) {
      disc(const Offset(4, 2), 27, sun);
      hill(
        Path()
          ..moveTo(-60, 22)
          ..cubicTo(-30, 0, 10, 8, 60, 26),
        far,
      );
      return;
    }
    disc(const Offset(6, 2), 46, glow);
    disc(const Offset(6, 2), 34, inner);
    disc(const Offset(6, 2), 22, sun);
    hill(
      Path()
        ..moveTo(-60, 14)
        ..cubicTo(-38, -6, -14, 4, 8, 14)
        ..cubicTo(30, 24, 42, 10, 60, 4),
      far,
    );
    hill(
      Path()
        ..moveTo(-60, 34)
        ..cubicTo(-36, 16, -8, 34, 18, 28)
        ..cubicTo(44, 22, 50, 20, 60, 24),
      middle,
    );
    hill(
      Path()
        ..moveTo(-60, 46)
        ..cubicTo(-24, 34, 16, 50, 60, 40),
      near,
    );
  }

  @override
  bool shouldRepaint(_WordPainter old) => old.ink != ink || old.small != small || old.ring != ring;
}
