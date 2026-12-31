/// A code another phone's camera reads: black on white in both themes, with the margin it needs.
library;

import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';

class QrBox extends StatelessWidget {
  const QrBox(this.data, {super.key, this.size = 200});
  final String data;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: 'Your code. A friend points their phone’s camera at it.',
    child: CustomPaint(size: Size.square(size), painter: _Squares(data)),
  );
}

class _Squares extends CustomPainter {
  _Squares(this.data);
  final String data;

  @override
  void paint(Canvas canvas, Size size) {
    final code = QrImage(QrCode.fromData(data: data, errorCorrectLevel: QrErrorCorrectLevel.M));
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFFFFFFFF));
    // Four squares of white all round, as readers expect.
    final square = size.width / (code.moduleCount + 8);
    final black = Paint()
      ..color = const Color(0xFF000000)
      ..isAntiAlias = false;
    for (var row = 0; row < code.moduleCount; row++) {
      for (var column = 0; column < code.moduleCount; column++) {
        if (!code.isDark(row, column)) continue;
        // A hair wider, so that no seam shows between neighbours.
        canvas.drawRect(Rect.fromLTWH((column + 4) * square, (row + 4) * square, square + .2, square + .2), black);
      }
    }
  }

  @override
  bool shouldRepaint(_Squares old) => old.data != data;
}
