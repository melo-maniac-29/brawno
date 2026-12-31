/// One mark for each workout, a week to a column. Says how often, never on which days.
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
    final most = weeks.reduce(max);
    // As high as fits, but no mark looks like a wall.
    final cap =
        size.height *
        (most <= 1
            ? 44
            : most <= 2
            ? 36
            : 28) /
        88;
    // Wide enough that the workouts of one week are told apart also where the picture is small.
    final gap = min(size.height * 6 / 88, size.height / max(most, 1) / 3);
    final high = min(cap, (size.height - gap * (most - 1)) / max(most, 1));
    canvas
      ..translate(0, size.height)
      // Leaning about the foot: the higher, the further right.
      ..skew(-_lean, 0);
    final paint = Paint();
    final current_ = current < 0 ? weeks.length : current;
    for (final (i, n) in weeks.indexed) {
      final left = i * step;
      if (n == 0) {
        paint.color = i > current_ ? colors.up2 : colors.planned;
        canvas.drawRect(Rect.fromLTWH(left, -2, width, 2), paint);
        continue;
      }
      paint.color = i == current ? colors.hot : colors.ink;
      for (var k = 0; k < n; k++) {
        final bottom = -k * (high + gap);
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTRB(left, bottom - high, left + width, bottom), const Radius.circular(1)),
          paint,
        );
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
