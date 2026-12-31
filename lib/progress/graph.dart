/// The one graph of the app: real points spaced by date, joined by straight lines.
library;

import 'dart:math';

import 'package:fit_app/progress/series.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/ui/words.dart';
import 'package:material_ui/material_ui.dart';

/// Room for the mark at an end.
const _edge = 8.0;

/// What a screen reader says of a graph: the first, the latest and the best.
String graphSays(String name, List<Point> points, String Function(int) format, DateTime now, {bool lower = false}) {
  String at(Point p) => '${format(p.value)} on ${shortDay(p.ms, now)}';
  if (points.length == 1) return '$name, one entry: ${at(points.single)}.';
  final best = [for (final p in points) p.value].reduce(lower ? min : max);
  return '$name, ${points.length} entries. First ${at(points.first)}, latest ${at(points.last)}, '
      'best ${format(best)}.';
}

/// A hill through [points], oldest first, with the first and the latest under it. Tapping or sliding
/// along it shows one point, and a screen reader steps from one to the next. [points] must not be
/// empty. The hill grows from the ground once.
class LineGraph extends StatefulWidget {
  const LineGraph(
    this.points, {
    super.key,
    required this.name,
    required this.format,
    required this.now,
    this.lowerIsBetter = false,
    this.weight = false,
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
    final at = _xs(widget.points, width);
    var nearest = 0;
    for (var i = 1; i < at.length; i++) {
      if ((at[i] - x).abs() < (at[nearest] - x).abs()) nearest = i;
    }
    if (nearest != _picked) setState(() => _picked = nearest);
  }

  String _at(int i) => '${widget.format(widget.points[i].value)}, ${shortDay(widget.points[i].ms, widget.now)}';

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
    final picked = _picked == null || _picked! >= points.length ? null : points[_picked!];
    final today = DateTime(widget.now.year, widget.now.month, widget.now.day);
    Widget end(Point p, CrossAxisAlignment side) => Column(
      crossAxisAlignment: side,
      children: [
        Text(dayOf(p.ms) == today ? 'Today' : shortDay(p.ms, widget.now), style: small),
        Text(widget.format(p.value), style: small),
      ],
    );

    final last = points.length - 1;
    final at = picked == null ? last : _picked!;
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: _says(),
      value: last == 0 ? null : _at(at),
      increasedValue: at >= last ? null : _at(at + 1),
      decreasedValue: at <= 0 || last == 0 ? null : _at(at - 1),
      onIncrease: at >= last ? null : () => setState(() => _picked = at + 1),
      onDecrease: at <= 0 || last == 0 ? null : () => setState(() => _picked = at - 1),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Always there, so picking a point moves nothing.
            Text(
              picked == null ? ' ' : '${widget.format(picked.value)}, ${shortDay(picked.ms, widget.now)}',
              textAlign: TextAlign.end,
              style: AppType.weight(600, 16),
            ),
            LayoutBuilder(
              builder: (context, size) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) => _pick(d.localPosition.dx, size.maxWidth),
                // Sideways only, so the page still scrolls under the finger.
                onHorizontalDragStart: (d) => _pick(d.localPosition.dx, size.maxWidth),
                onHorizontalDragUpdate: (d) => _pick(d.localPosition.dx, size.maxWidth),
                child: TweenAnimationBuilder(
                  tween: Tween(begin: motion(context, 400) == Duration.zero ? 1.0 : 0.0, end: 1.0),
                  duration: motion(context, 400),
                  curve: Curves.easeOut,
                  builder: (context, part, _) => CustomPaint(
                    size: Size(size.maxWidth, 200),
                    painter: _Line(points, c, part: part, lowerIsBetter: widget.lowerIsBetter, picked: _picked),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            if (points.length == 1)
              end(points.single, CrossAxisAlignment.center)
            else
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 16,
                children: [end(points.first, CrossAxisAlignment.start), end(points.last, CrossAxisAlignment.end)],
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
  Widget build(BuildContext context) => ChosenWords(ranges, chosen, onChoose);
}

/// Where each point is from left to right: by its date, from the first one to the latest.
List<double> _xs(List<Point> points, double width) {
  final from = points.first.ms;
  final to = points.last.ms;
  return [
    for (final p in points)
      points.length == 1 || to == from ? width / 2 : _edge + (width - 2 * _edge) * (p.ms - from) / (to - from),
  ];
}

class _Line extends CustomPainter {
  _Line(this.points, this.colors, {required this.part, required this.lowerIsBetter, this.picked});
  final List<Point> points;
  final AppColors colors;

  /// How much of it is drawn, from the left.
  final double part;
  final bool lowerIsBetter;
  final int? picked;

  @override
  void paint(Canvas canvas, Size size) {
    var low = points.first.value, high = points.first.value;
    for (final p in points) {
      low = min(low, p.value);
      high = max(high, p.value);
    }
    // The lowest point still stands a quarter up, so that there is always a hill.
    final ground = size.height;
    double y(int value) {
      if (high == low) return ground * 0.45;
      final up = (value - low) / (high - low);
      return _edge + (ground * 0.75 - _edge) * (lowerIsBetter ? up : 1 - up);
    }

    final x = _xs(points, size.width);
    // It grows from the ground.
    final spots = [for (final (i, p) in points.indexed) Offset(x[i], ground - (ground - y(p.value)) * part)];
    if (spots.length > 1) {
      final ridge = Path()..moveTo(spots.first.dx, spots.first.dy);
      for (final spot in spots.skip(1)) {
        ridge.lineTo(spot.dx, spot.dy);
      }
      final hill = Path.from(ridge)
        ..lineTo(spots.last.dx, ground)
        ..lineTo(spots.first.dx, ground)
        ..close();
      canvas
        ..drawPath(hill, Paint()..color = colors.hot)
        ..drawPath(
          ridge,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..strokeJoin = StrokeJoin.round
            ..strokeCap = StrokeCap.round
            ..color = colors.ink,
        );
    }
    // The dot says where the latest is, and nothing about whether that is good.
    canvas.drawCircle(spots.last, 6, Paint()..color = colors.ink);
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
      old.points != points || old.picked != picked || old.colors != colors || old.part != part;
}
