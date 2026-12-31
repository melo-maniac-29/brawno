/// One star for each workout, a week to a column. A week without one is left empty, never marked.
library;

import 'dart:math';

import 'package:fit_app/progress/year.dart';
import 'package:fit_app/ui/dates.dart';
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
    final radius = min(step, apart) * 0.45;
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

/// One dot for each workout, a month to a column, two dots across, from the month of [from] to that of
/// [to]. This month is orange. Months without one stay empty and are not said.
class MonthDots extends StatelessWidget {
  const MonthDots(this.days, {super.key, required this.from, required this.to, required this.now});

  /// The days of the workouts; those outside [from] to [to] are left out.
  final List<DateTime> days;
  final DateTime from, to, now;

  static const _dot = 9.0, _gap = 2.0;

  List<(DateTime, int)> get months => [
    for (var m = DateTime(from.year, from.month); !m.isAfter(to); m = DateTime(m.year, m.month + 1))
      (m, days.where((d) => d.year == m.year && d.month == m.month && !d.isBefore(from) && !d.isAfter(to)).length),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final shown = months;
    final most = shown.fold(0, (most, m) => max(most, m.$2));
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: [
        for (final (month, n) in shown)
          if (n > 0) '${monthName(month, month)} $n',
      ].join(', '),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final (month, n) in shown)
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  SizedBox(
                    width: 2 * _dot + _gap,
                    height: max((most + 1) ~/ 2, 3) * (_dot + _gap),
                    child: Wrap(
                      spacing: _gap,
                      runSpacing: _gap,
                      verticalDirection: VerticalDirection.up,
                      children: [
                        for (var i = 0; i < n; i++)
                          SizedBox.square(
                            dimension: _dot,
                            child: DecoratedBox(
                              decoration: ShapeDecoration(
                                shape: const CircleBorder(),
                                color: month.year == now.year && month.month == now.month ? c.mark : c.ink,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    // Its first letter where the whole short name has no room.
                    child: Text(
                      monthName(month, month).substring(0, shown.length > 7 ? 1 : 3),
                      style: AppType.small.copyWith(color: c.dim),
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
