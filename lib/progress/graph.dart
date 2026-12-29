/// The one graph of the app: real points spaced by date, joined by straight lines.
library;

import 'dart:math';

import 'package:fit_app/progress/series.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

/// Room for the dot of a point at an edge.
const _edge = 8.0;

/// What a screen reader says of a graph: the first, the latest and the best.
String graphSays(String name, List<Point> points, String Function(int) format, DateTime now, {bool lower = false}) {
  String at(Point p) => '${format(p.value)} on ${shortDay(p.ms, now)}';
  if (points.length == 1) return '$name, one entry: ${at(points.single)}.';
  final best = [for (final p in points) p.value].reduce(lower ? min : max);
  return '$name, ${points.length} entries. First ${at(points.first)}, latest ${at(points.last)}, '
      'best ${format(best)}.';
}

/// A line through [points], oldest first, with its highest and lowest value and its days.
/// Tapping or sliding along it shows one point. [points] must not be empty.
class LineGraph extends StatefulWidget {
  const LineGraph(
    this.points, {
    super.key,
    required this.name,
    required this.format,
    required this.now,
    this.lowerIsBetter = false,
    this.weight = false,
    this.height = 144,
    this.bare = false,
  });
  final List<Point> points;

  /// What is drawn, for a screen reader.
  final String name;
  final String Function(int) format;
  final DateTime now;

  /// Drawn upside down, so that better is still up.
  final bool lowerIsBetter;

  /// A body weight, where neither end is the best.
  final bool weight;
  final double height;

  /// The line alone, for a glance: no values, days or picking. A screen reader still hears them.
  final bool bare;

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

  void _pick(double x, double width) {
    final at = _xs(widget.points, widget.now, width);
    var nearest = 0;
    for (var i = 1; i < at.length; i++) {
      if ((at[i] - x).abs() < (at[nearest] - x).abs()) nearest = i;
    }
    if (nearest != _picked) setState(() => _picked = nearest);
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
    final text = Theme.of(context).textTheme;
    final small = text.labelMedium!.copyWith(color: c.dim);
    final points = widget.points;
    final values = [for (final p in points) p.value];
    final low = values.reduce(min), high = values.reduce(max);
    final top = widget.lowerIsBetter ? low : high, bottom = widget.lowerIsBetter ? high : low;
    final picked = _picked == null || _picked! >= points.length ? null : points[_picked!];
    final today = DateTime(widget.now.year, widget.now.month, widget.now.day);
    String day(int ms) => dayOf(ms) == today ? 'Today' : shortDay(ms, widget.now);

    if (widget.bare) {
      return Semantics(
        container: true,
        excludeSemantics: true,
        label: _says(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: CustomPaint(
            size: Size(double.infinity, widget.height),
            painter: _Line(points, widget.now, c, lowerIsBetter: widget.lowerIsBetter, bare: true),
          ),
        ),
      );
    }

    return Semantics(
      container: true,
      excludeSemantics: true,
      label: _says(),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Always there, so picking a point moves nothing.
            Text(
              picked == null ? ' ' : '${widget.format(picked.value)}, ${shortDay(picked.ms, widget.now)}',
              textAlign: TextAlign.end,
              style: text.titleSmall,
            ),
            Text(widget.format(top), style: small),
            LayoutBuilder(
              builder: (context, size) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) => _pick(d.localPosition.dx, size.maxWidth),
                // Sideways only, so the page still scrolls under the finger.
                onHorizontalDragStart: (d) => _pick(d.localPosition.dx, size.maxWidth),
                onHorizontalDragUpdate: (d) => _pick(d.localPosition.dx, size.maxWidth),
                child: CustomPaint(
                  size: Size(size.maxWidth, widget.height),
                  painter: _Line(
                    points,
                    widget.now,
                    c,
                    lowerIsBetter: widget.lowerIsBetter,
                    picked: _picked,
                    full: true,
                    weight: widget.weight,
                  ),
                ),
              ),
            ),
            // One value needs saying once.
            if (top != bottom) Text(widget.format(bottom), style: small),
            const SizedBox(height: 8),
            if (points.length == 1)
              Text(day(points.single.ms), textAlign: TextAlign.center, style: small)
            else
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 16,
                children: [
                  Text(day(points.first.ms), style: small),
                  Text('Today', style: small),
                ],
              ),
            if (widget.lowerIsBetter) Text('Higher is less help.', style: small),
          ],
        ),
      ),
    );
  }
}

/// The shape of the last months in a few pixels, beside words that say it.
class SparkLine extends StatelessWidget {
  const SparkLine(this.points, {super.key, required this.now});
  final List<Point> points;
  final DateTime now;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: const Size(64, 32),
      painter: _Line(points, now, context.colors, lowerIsBetter: false, bare: false),
    ),
  );
}

/// Where each point is from left to right: by its date, from the first one to today.
List<double> _xs(List<Point> points, DateTime now, double width) {
  final from = points.first.ms;
  final to = max(points.last.ms, now.millisecondsSinceEpoch);
  return [
    for (final p in points)
      points.length == 1 || to == from ? width / 2 : _edge + (width - 2 * _edge) * (p.ms - from) / (to - from),
  ];
}

class _Line extends CustomPainter {
  _Line(
    this.points,
    this.now,
    this.colors, {
    required this.lowerIsBetter,
    this.picked,
    this.full = false,
    this.bare = false,
    this.weight = false,
  });
  final List<Point> points;
  final DateTime now;
  final AppColors colors;
  final bool lowerIsBetter;

  /// The large graph: grid, a dot for each point and a thick line.
  final bool full;

  /// The thick line without grid or dots.
  final bool bare;

  /// A body weight, which is not work done.
  final bool weight;
  final int? picked;

  @override
  void paint(Canvas canvas, Size size) {
    var low = points.first.value, high = points.first.value;
    for (final p in points) {
      low = min(low, p.value);
      high = max(high, p.value);
    }
    double y(int value) {
      if (high == low) return size.height / 2;
      final up = (value - low) / (high - low);
      return _edge + (size.height - 2 * _edge) * (lowerIsBetter ? up : 1 - up);
    }

    if (full) {
      final grid = Paint()..color = colors.line;
      for (final at in high == low ? [size.height / 2] : [_edge, size.height / 2, size.height - _edge]) {
        canvas.drawLine(Offset(0, at), Offset(size.width, at), grid);
      }
    }

    final x = _xs(points, now, size.width);
    final spots = [for (final (i, p) in points.indexed) Offset(x[i], y(p.value))];
    final path = Path()..moveTo(spots.first.dx, spots.first.dy);
    for (final spot in spots.skip(1)) {
      path.lineTo(spot.dx, spot.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = full || bare ? 3 : 1.5
        ..strokeJoin = StrokeJoin.round
        ..color = full || bare ? colors.ink : colors.dim,
    );
    // Each point shows while there is room to tell them apart.
    if (full && points.length <= 40) {
      final dot = Paint()..color = colors.ink;
      for (final spot in spots) {
        canvas.drawCircle(spot, 3, dot);
      }
    }
    // Red is for work done, which a bare line says by itself.
    if (!bare) canvas.drawCircle(spots.last, full ? 7 : 3, Paint()..color = full && !weight ? colors.hot : colors.ink);
    final at = picked;
    if (at != null && at < spots.length) {
      canvas.drawLine(Offset(spots[at].dx, 0), Offset(spots[at].dx, size.height), Paint()..color = colors.dim);
      canvas.drawCircle(
        spots[at],
        8,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = colors.ink,
      );
    }
  }

  @override
  bool shouldRepaint(_Line old) =>
      old.points != points || old.picked != picked || old.colors != colors || old.now != now;
}
