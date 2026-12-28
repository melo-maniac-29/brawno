import 'dart:math';

import 'package:fit_app/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

/// The lean of the logo.
const _lean = 14 * pi / 180;

/// A rectangle that leans like the logo, with almost sharp corners. It stays inside its box.
class SlantBorder extends OutlinedBorder {
  const SlantBorder({super.side, this.radius = 3, this.lean = _lean});
  final double radius, lean;

  @override
  SlantBorder copyWith({BorderSide? side}) => SlantBorder(side: side ?? this.side, radius: radius, lean: lean);

  @override
  SlantBorder scale(double t) => SlantBorder(side: side.scale(t), radius: radius * t, lean: lean);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final shift = min(rect.height * tan(lean), rect.width / 2);
    final corners = [
      Offset(rect.left + shift, rect.top),
      rect.topRight,
      Offset(rect.right - shift, rect.bottom),
      rect.bottomLeft,
    ];
    final path = Path();
    for (var i = 0; i < 4; i++) {
      final corner = corners[i], before = corners[(i + 3) % 4], after = corners[(i + 1) % 4];
      Offset towards(Offset other) {
        final way = other - corner;
        return way.distance == 0 ? corner : corner + way * min(radius / way.distance, 0.5);
      }

      final start = towards(before), end = towards(after);
      i == 0 ? path.moveTo(start.dx, start.dy) : path.lineTo(start.dx, start.dy);
      path.quadraticBezierTo(corner.dx, corner.dy, end.dx, end.dy);
    }
    return path..close();
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => getOuterPath(rect.deflate(side.strokeInset));

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none || side.width == 0) return;
    canvas.drawPath(getOuterPath(rect.deflate(side.width / 2)), side.toPaint());
  }

  @override
  bool operator ==(Object other) =>
      other is SlantBorder && other.side == side && other.radius == radius && other.lean == lean;

  @override
  int get hashCode => Object.hash(side, radius, lean);
}

/// The mark for a set: filled with a tick when done, outlined when not.
class SetTick extends StatelessWidget {
  const SetTick({super.key, required this.done, this.current = false});
  final bool done, current;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: 28,
      height: 20,
      decoration: ShapeDecoration(
        color: done ? c.hot : null,
        shape: SlantBorder(
          radius: 2,
          side: done ? BorderSide.none : BorderSide(color: current ? c.ink : c.dim, width: 1.5),
        ),
      ),
      child: done ? const Icon(Icons.check, size: 16, color: Colors.white) : null,
    );
  }
}

/// A workout at a glance: one stripe per set, a gap between exercises.
class SetStripes extends StatelessWidget {
  const SetStripes(this.exercises, {super.key, this.current});

  /// For every exercise, whether each of its sets is done.
  final List<List<bool>> exercises;

  /// The set being done now, as (exercise, set).
  final (int, int)? current;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final all = exercises.expand((sets) => sets);
    if (all.isEmpty) return const SizedBox.shrink();
    return Semantics(
      label: '${all.where((done) => done).length} of ${all.length} sets done',
      // A long workout gets thinner gaps instead of overflowing.
      child: Row(
        spacing: all.length > 30 ? 5 : 11,
        children: [
          for (final (e, sets) in exercises.indexed)
            if (sets.isNotEmpty)
              Expanded(
                flex: sets.length,
                child: Row(
                  children: [
                    for (final (s, done) in sets.indexed)
                      Expanded(
                        child: Container(
                          height: 8,
                          decoration: ShapeDecoration(
                            color: done ? c.hot : (current == (e, s) ? c.ink : c.up2),
                            shape: const SlantBorder(radius: 0, lean: 32 * pi / 180),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

/// The three nested curves of the logo. They empty from the outside in as [part] goes from 1 to 0.
class Bowls extends StatelessWidget {
  const Bowls(this.part, {super.key, this.tail = 160});
  final double part;

  /// Length of the straight lines before the curve.
  final double tail;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: AspectRatio(
      aspectRatio: (tail + 136) / 183,
      child: CustomPaint(painter: _BowlsPainter(part.clamp(0, 1).toDouble(), tail, context.colors)),
    ),
  );
}

class _BowlsPainter extends CustomPainter {
  _BowlsPainter(this.part, this.tail, this.colors);
  final double part, tail;
  final AppColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    const radii = [82.0, 56.0, 30.0];
    canvas
      ..scale(size.height / 183)
      ..translate(39, 0)
      ..skew(-tan(12 * pi / 180), 0);
    final brush = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 19;
    for (final (i, r) in radii.indexed) {
      final start = 14.0 + i * 34;
      final line = Path()
        ..moveTo(start, 91.5 - r)
        ..lineTo(tail, 91.5 - r)
        ..arcToPoint(Offset(tail, 91.5 + r), radius: Radius.circular(r))
        ..lineTo(start - 14, 91.5 + r);
      canvas.drawPath(line, brush..color = colors.up2);
      final left = (part * 3 - (2 - i)).clamp(0.0, 1.0);
      if (left == 0) continue;
      final metric = line.computeMetrics().single;
      canvas.drawPath(metric.extractPath(0, metric.length * left), brush..color = colors.hot);
    }
  }

  @override
  bool shouldRepaint(_BowlsPainter old) => old.part != part || old.tail != tail || old.colors != colors;
}

/// The logo. The shapes are those of docs/design/logo/mark.svg.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 26});
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _MarkPainter(context.colors.hot));
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..scale(size.width / 392)
      ..translate(202, 196)
      ..scale(1.12)
      ..skew(-tan(12 * pi / 180), 0)
      ..translate(-256, -256);
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 24;
    final fill = Paint()..color = color;
    void bowl(double x, double end, double middle, double r, double back, Paint paint) => canvas.drawPath(
      Path()
        ..moveTo(x, middle - r)
        ..lineTo(end, middle - r)
        ..arcToPoint(Offset(end, middle + r), radius: Radius.circular(r))
        ..lineTo(back, middle + r),
      paint,
    );
    bowl(150, 292, 180, 76, 150, line);
    bowl(184, 292, 180, 45, 184, line);
    bowl(218, 292, 180, 26, 218, fill);
    bowl(132, 312, 332, 76, 114, line);
    bowl(166, 312, 332, 45, 148, line);
    bowl(200, 312, 332, 26, 191, fill);
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.color != color;
}
