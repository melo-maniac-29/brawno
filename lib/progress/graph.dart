/// The one graph of the app: real points spaced by date. A lift is a hill through the best of each
/// week or month; a body weight joins each weighing.
library;

import 'dart:math';

import 'package:fit_app/progress/series.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/progress/underlined.dart';
import 'package:material_ui/material_ui.dart';

/// How a graph looks: its colours and strokes are said here and nowhere else.
abstract final class GraphStyle {
  /// The line and a set done.
  static Color mark(AppColors c) => c.ink;
  static const width = 1.5;

  /// Weeks without a workout: dots along the level.
  static Color rest(AppColors c) => c.dim;

  /// A workout under the line over the weeks, a point of a short line, and the latest one.
  static const workout = 2.0, dot = 2.5, latest = 4.5;
}

/// Room for the mark at an end.
const _edge = 8.0;

/// Room above the drawing for the words of the best.
const _sky = 44.0;

/// With fewer points than this there is no hill yet, only dots joined.
const _hillFrom = 5;

/// What a screen reader says of a graph: the first, the latest and the best.
String graphSays(String name, List<Point> points, String Function(int) format, DateTime now, {bool lower = false}) {
  String at(Point p) => '${format(p.value)} on ${shortDay(p.ms, now)}';
  if (points.length == 1) return '$name, one entry: ${at(points.single)}.';
  final best = [for (final p in points) p.value].reduce(lower ? min : max);
  return '$name, ${points.length} entries. First ${at(points.first)}, latest ${at(points.last)}, '
      'best ${format(best)}.';
}

/// [points], oldest first, with the first and the latest under it. Tapping or sliding along it shows
/// one point, tapping that one again opens it, and a screen reader steps from one to the next.
/// [points] must not be empty. It grows from the ground once.
class LineGraph extends StatefulWidget {
  const LineGraph(
    this.points, {
    super.key,
    required this.name,
    required this.format,
    required this.now,
    required this.step,
    this.lowerIsBetter = false,
    this.weight = false,
    this.detail,
    this.onOpen,
  });
  final List<Point> points;

  /// What is drawn, for a screen reader.
  final String name;
  final String Function(int) format;
  final DateTime now;

  /// The foot of the drawing is rounded down to a whole one of these. See [groundStep].
  final int step;

  /// Drawn upside down, so that better is still up.
  final bool lowerIsBetter;

  /// A body weight: a line, where neither end is the best.
  final bool weight;

  /// More to say of the point at an index, as "10 times".
  final String? Function(int)? detail;

  /// Opens what the point at an index is of.
  final ValueChanged<int>? onOpen;

  @override
  State<LineGraph> createState() => _LineGraphState();
}

class _LineGraphState extends State<LineGraph> {
  int? _picked;

  @override
  void didUpdateWidget(LineGraph old) {
    super.didUpdateWidget(old);
    if (old.points.length != widget.points.length || old.name != widget.name) _picked = null;
  }

  int _nearest(double x, double width) {
    final at = _xs(widget.points, width);
    var nearest = 0;
    for (var i = 1; i < at.length; i++) {
      if ((at[i] - x).abs() < (at[nearest] - x).abs()) nearest = i;
    }
    return nearest;
  }

  void _pick(double x, double width) {
    final nearest = _nearest(x, width);
    if (nearest != _picked) setState(() => _picked = nearest);
  }

  void _tap(double x, double width) {
    if (_nearest(x, width) == _picked) {
      widget.onOpen?.call(_picked!);
    } else {
      _pick(x, width);
    }
  }

  String _at(int i) {
    final point = widget.points[i];
    final more = widget.detail?.call(i);
    return '${shortDay(point.ms, widget.now)}: ${widget.format(point.value)}${more == null ? '' : ', $more'}';
  }

  String _says() {
    final points = widget.points;
    if (!widget.weight || points.length == 1) {
      return graphSays(widget.name, points, widget.format, widget.now, lower: widget.lowerIsBetter);
    }
    String at(Point p) => '${widget.format(p.value)} on ${shortDay(p.ms, widget.now)}';
    return '${widget.name}, ${points.length} entries. First ${at(points.first)}, latest ${at(points.last)}.';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final small = AppType.small.copyWith(color: c.dim);
    final points = widget.points;
    final picked = _picked == null || _picked! >= points.length ? null : _picked;
    final today = DateTime(widget.now.year, widget.now.month, widget.now.day);
    String day(Point p) => dayOf(p.ms) == today ? 'Today' : shortDay(p.ms, widget.now);

    // The best has its own mark where neither end says it.
    int? best;
    if (!widget.weight && points.length > 2) {
      var at = 0;
      for (var i = 1; i < points.length; i++) {
        final by = points[i].value - points[at].value;
        if (widget.lowerIsBetter ? by < 0 : by > 0) at = i;
      }
      final said = widget.format(points[at].value);
      if (said != widget.format(points.first.value) && said != widget.format(points.last.value)) best = at;
    }
    final big = isBigText(context);
    final height = big ? 160.0 : 200.0;
    final last = points.length - 1;
    final at = picked ?? last;
    final byMonth = last > 0 && daysBetween(points.first.ms, points.last.ms) > 100;
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: _says(),
      value: last == 0 ? null : _at(at),
      increasedValue: at >= last ? null : _at(at + 1),
      decreasedValue: at <= 0 || last == 0 ? null : _at(at - 1),
      onIncrease: at >= last ? null : () => setState(() => _picked = at + 1),
      onDecrease: at <= 0 || last == 0 ? null : () => setState(() => _picked = at - 1),
      onTap: widget.onOpen == null ? null : () => widget.onOpen!(at),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // With large words the three numbers stand here, not in or over the drawing.
            if (big && picked == null)
              Text(
                bound(
                  [
                    '${day(points.first)}: ${widget.format(points.first.value)}.',
                    if (best != null) 'Best: ${widget.format(points[best].value)}.',
                    if (last > 0) '${day(points.last)}: ${widget.format(points.last.value)}.',
                  ].join(' '),
                ),
                style: AppType.text,
              )
            else
              // The latest, or the one picked. Always there, so picking moves nothing.
              Text(
                picked == null ? widget.format(points.last.value) : _at(picked),
                textAlign: TextAlign.end,
                style: AppType.weight(500, 15),
              ),
            const SizedBox(height: 4),
            LayoutBuilder(
              builder: (context, size) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) => _tap(d.localPosition.dx, size.maxWidth),
                // Sideways only, so the page still scrolls under the finger.
                onHorizontalDragStart: (d) => _pick(d.localPosition.dx, size.maxWidth),
                onHorizontalDragUpdate: (d) => _pick(d.localPosition.dx, size.maxWidth),
                child: TweenAnimationBuilder(
                  tween: Tween(begin: motion(context, 400) == Duration.zero ? 1.0 : 0.0, end: 1.0),
                  duration: motion(context, 400),
                  curve: Curves.easeOut,
                  builder: (context, part, _) => CustomPaint(
                    size: Size(size.maxWidth, height),
                    painter: HillPainter(
                      points,
                      c,
                      step: widget.step,
                      part: part,
                      lowerIsBetter: widget.lowerIsBetter,
                      hill: !widget.weight,
                      byMonth: byMonth,
                      accent: true,
                      best: best,
                      bestSays: best == null || big ? null : widget.format(points[best].value),
                      picked: picked,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Container(height: 1, color: c.line),
            const SizedBox(height: 8),
            if (points.length == 1)
              Text(day(points.single), textAlign: TextAlign.center, style: small)
            else
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 16,
                children: [
                  Text(day(points.first), style: small),
                  Text(day(points.last), style: small),
                ],
              ),
            if (!widget.weight && points.length >= _hillFrom)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  [
                    'The line is your best of each ${byMonth ? 'month' : 'week'}.',
                    // A dot shows apart from the line only where a workout stayed under it.
                    if (hillOf(points, byMonth: byMonth, lower: widget.lowerIsBetter).fold(0, (n, s) => n + s.length) <
                        points.length)
                      'A dot is one workout.',
                  ].join(' '),
                  style: small,
                ),
              ),
            if (widget.lowerIsBetter) Text('Higher is less help.', style: small),
          ],
        ),
      ),
    );
  }
}

/// How long a graph goes back, as words. The one chosen has a line under it.
class RangeWords extends StatelessWidget {
  const RangeWords(this.chosen, this.onChoose, {super.key});
  final int chosen;
  final ValueChanged<int> onChoose;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.fromLTRB(24, 8, 24, 8), child: UnderWords(ranges, chosen, onChoose));
}

/// Where each point is from left to right: by its date, from the first one to the latest.
List<double> _xs(List<Point> points, double width, [double edge = _edge]) {
  final from = points.first.ms;
  final to = points.last.ms;
  return [
    for (final p in points)
      points.length == 1 || to == from ? width / 2 : edge + (width - 2 * edge) * (p.ms - from) / (to - from),
  ];
}

/// The drawing itself, also of a profile's lift and of a picture to share.
class HillPainter extends CustomPainter {
  HillPainter(
    this.points,
    this.colors, {
    required this.step,
    this.part = 1,
    this.lowerIsBetter = false,
    this.hill = true,
    this.byMonth = true,
    this.rest = 21,
    this.accent = false,
    this.best,
    this.bestSays,
    this.picked,
    this.latest,
  });
  final List<Point> points;
  final AppColors colors;

  /// The colour of the latest point, where it is not the line's.
  final Color? latest;
  final int step;

  /// How much of it has grown from the ground.
  final double part;
  final bool lowerIsBetter;

  /// Filled under the best of each week or month, [byMonth]; else a line.
  final bool hill;
  final bool byMonth;

  /// Days without a workout that are a break.
  final int rest;

  /// The big graph of a page: its latest point is in the action colour.
  final bool accent;
  final int? best;
  final String? bestSays;
  final int? picked;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    final ground = groundOf(points, step, lower: lowerIsBetter);
    var far = points.first.value;
    for (final p in points) {
      far = lowerIsBetter ? min(far, p.value) : max(far, p.value);
    }
    final sky = best == null ? _edge : min(_sky, size.height * 0.3);
    final foot = size.height;
    final span = (far - ground).abs();
    double y(int value) {
      final up = span == 0 ? 0.5 : (value - ground).abs() / span;
      return foot - (foot - sky) * up * part;
    }

    final x = _xs(points, size.width);
    final spots = [for (final (i, p) in points.indexed) Offset(x[i], y(p.value))];
    double across(int ms) =>
        _xs([(ms: points.first.ms, value: 0), (ms: ms, value: 0), (ms: points.last.ms, value: 0)], size.width)[1];

    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = GraphStyle.width
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..color = GraphStyle.mark(colors);
    if (hill && points.length >= _hillFrom) {
      (double, double)? left;
      for (final tops in hillOf(points, byMonth: byMonth, lower: lowerIsBetter, rest: rest)) {
        final ridge = Path();
        var at = Offset(across(tops.first.from), y(tops.first.value));
        ridge.moveTo(at.dx, at.dy);
        for (final (i, top) in tops.indexed) {
          final from = Offset(across(top.from), y(top.value));
          if (i > 0) ridge.lineTo(from.dx, from.dy);
          at = Offset(across(top.to), y(top.value));
          ridge.lineTo(at.dx, at.dy);
        }
        final start = across(tops.first.from);
        // A break is a quiet dotted stretch at the same level, not a fall.
        if (left case (final x0, final level)) {
          final quiet = Paint()..color = GraphStyle.rest(colors);
          for (var x = x0 + 6; x < start - 3; x += 7) {
            canvas.drawCircle(Offset(x, level), 1.5, quiet);
          }
        }
        canvas.drawPath(ridge, line);
        left = (at.dx, at.dy);
      }
    } else if (spots.length > 1) {
      final joined = Path()..moveTo(spots.first.dx, spots.first.dy);
      for (final spot in spots.skip(1)) {
        joined.lineTo(spot.dx, spot.dy);
      }
      canvas.drawPath(joined, line);
    }
    final dot = Paint()..color = GraphStyle.mark(colors);
    // Under the line, each workout where it was.
    if (hill && accent && points.length >= _hillFrom) {
      final one = Paint()..color = colors.planned;
      for (final spot in spots) {
        canvas.drawCircle(spot, GraphStyle.workout, one);
      }
    }
    // A handful of points is unreadable without them; past that the line is enough.
    if (points.length < _hillFrom) {
      for (final spot in spots) {
        canvas.drawCircle(spot, GraphStyle.dot, dot);
      }
    }
    canvas.drawCircle(spots.last, GraphStyle.latest, Paint()..color = latest ?? (accent ? colors.mark : dot.color));
    if (best case final at?) {
      final over = spots[at].translate(0, -12);
      canvas.drawCircle(
        spots[at],
        GraphStyle.latest + 3,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = dot.color,
      );
      if (bestSays case final said?) {
        final words = TextPainter(
          text: TextSpan(
            text: said,
            style: AppType.weight(600, 14).copyWith(color: colors.ink),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final left = (over.dx - words.width / 2).clamp(0.0, max(0.0, size.width - words.width)).toDouble();
        words
          ..paint(canvas, Offset(left, max(0.0, over.dy - 10 - words.height)))
          ..dispose();
      }
    }
    final at = picked;
    if (at != null && at < spots.length) {
      canvas.drawLine(Offset(spots[at].dx, 0), Offset(spots[at].dx, foot), Paint()..color = colors.dim);
      canvas.drawCircle(spots[at], 8, line);
    }
  }

  @override
  bool shouldRepaint(HillPainter old) =>
      old.points != points || old.picked != picked || old.colors != colors || old.part != part;
}
