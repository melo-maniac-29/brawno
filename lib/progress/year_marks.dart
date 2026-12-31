/// One star for each workout, a week to a column. A week without one is left empty, never marked.
library;

import 'dart:math';

import 'package:fit_app/progress/year.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:material_ui/material_ui.dart';

/// How far a column leans, from its foot.
final _lean = tan(14 * pi / 180);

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

/// Where the columns stand in a picture of this width: the first one's left edge, and from one to the next.
/// The top of the last column stays inside.
({double width, double step}) _columns(double width, double height, int columns) {
  final room = width - height * _lean;
  final gap = min(2.0, room / columns / 3);
  final column = (room - gap * (columns - 1)) / columns;
  return (width: column, step: column + gap);
}

class _Marks extends CustomPainter {
  _Marks(this.weeks, this.current, this.colors);
  final List<int> weeks;
  final int current;
  final AppColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final (:width, :step) = _columns(size.width, size.height, weeks.length);
    // Stars stacked from the foot, as large as their column and the busiest week allow.
    final most = max(weeks.reduce(max), 1);
    final apart = min(min(step, 14.0), size.height / most);
    final radius = min(width, apart * 0.8) / 2;
    final paint = Paint();
    for (final (i, n) in weeks.indexed) {
      paint.color = i == current ? colors.mark : colors.ink;
      for (var k = 0; k < n; k++) {
        canvas.drawCircle(Offset(i * step + width / 2, size.height - radius - k * apart), radius, paint);
      }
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
            final (:width, :step) = _columns(room.maxWidth, marksHeight, year.weeks.length);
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
