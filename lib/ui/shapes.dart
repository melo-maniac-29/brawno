import 'package:fit_app/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

/// The logo: a bar and a sun. The shapes are those of docs/design/logo/mark.svg.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 26});
  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _MarkPainter(context.colors.ink, context.colors.mark));
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.bar, this.sun);
  final Color bar, sun;

  @override
  void paint(Canvas canvas, Size size) {
    // Drawn on 100, and cut to what is painted: 25 to 82 across, 16 to 84 down.
    canvas
      ..scale(size.height / 68)
      ..translate(-19.5, -16)
      ..drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(25, 16, 15, 68), const Radius.circular(7.5)),
        Paint()..color = bar,
      )
      ..drawCircle(const Offset(59, 61), 23, Paint()..color = sun);
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.bar != bar || old.sun != sun;
}
