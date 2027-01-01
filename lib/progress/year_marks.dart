/// A year as one thin bar for each week, wherever a year is drawn.
library;

import 'dart:math';

import 'package:fit_app/progress/year.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:material_ui/material_ui.dart';

class YearMarks extends StatelessWidget {
  const YearMarks(this.weeks, {super.key, required this.current, required this.height});

  /// Workouts of each column; those after [current] are still to come. -1 for none that is this week.
  final List<int> weeks;
  final int current;
  final double height;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size(double.infinity, height), painter: _Marks(weeks, current, context.colors));
}

/// Where the columns stand in a picture of this width: a column's width, and from one to the next.
({double width, double step}) _columns(double width, int columns) {
  final gap = min(2.0, width / columns / 3);
  final column = (width - gap * (columns - 1)) / columns;
  return (width: column, step: column + gap);
}

class _Marks extends CustomPainter {
  _Marks(this.weeks, this.current, this.colors);
  final List<int> weeks;
  final int current;
  final AppColors colors;

  /// The bars of You: as high as the week had workouts of the most in any, a small tick for none.
  /// Weeks still to come are left out.
  @override
  void paint(Canvas canvas, Size size) {
    final (:width, :step) = _columns(size.width, weeks.length);
    final most = max(weeks.reduce(max), 1);
    final bar = Paint()..color = colors.ink;
    final tick = Paint()..color = colors.planned;
    for (final (i, n) in weeks.indexed) {
      if (n <= 0 && current >= 0 && i > current) continue;
      final wide = min(n > 0 ? 6.0 : 10.0, width);
      final high = n > 0 ? max(4.0, size.height * n / most) : 2.0;
      canvas.drawRect(Rect.fromLTWH(i * step + (width - wide) / 2, size.height - high, wide, high), n > 0 ? bar : tick);
    }
  }

  @override
  bool shouldRepaint(_Marks old) => old.weeks != weeks || old.current != current || old.colors != colors;
}

/// The months under the marks, each at its column, and "Now" at the last one so far. They are read with
/// the sentence of the marks, not one by one.
class MarkLabels extends StatelessWidget {
  const MarkLabels(this.year, {super.key, required this.marksHeight, this.few = false});
  final YearMarksData year;
  final double marksHeight;
  final bool few;

  @override
  Widget build(BuildContext context) {
    final style = AppType.small.copyWith(color: context.colors.dim);
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 2);
    return ExcludeSemantics(
      child: SizedBox(
        height: scaler.scale(style.fontSize!) * 1.4,
        child: LayoutBuilder(
          builder: (context, room) {
            final (:width, :step) = _columns(room.maxWidth, year.weeks.length);
            double wide(String text) {
              final painter = TextPainter(
                text: TextSpan(text: text, style: DefaultTextStyle.of(context).style.merge(style)),
                textDirection: TextDirection.ltr,
                textScaler: scaler,
              )..layout();
              final size = painter.width;
              painter.dispose();
              return size;
            }

            final placed = <Widget>[];
            var free = 0.0;
            // What ends the year keeps its room: no month runs into it.
            final end = switch (year.end) {
              final end? => min(year.current * step, room.maxWidth - wide(end)) - 8,
              null => double.infinity,
            };
            for (final (column, text) in year.labels(few: few)) {
              final size = wide(text);
              final last = column == year.current && text == year.end;
              // "Now" ends with the marks; a month begins with its column.
              final left = min(column * step, room.maxWidth - size);
              if (!last && (left < free || left + size > end)) continue;
              free = left + size + 8;
              placed.add(
                Positioned(
                  left: max(0, left),
                  child: Text(text, style: style, textScaler: scaler),
                ),
              );
            }
            return Stack(clipBehavior: Clip.none, children: placed);
          },
        ),
      ),
    );
  }
}
