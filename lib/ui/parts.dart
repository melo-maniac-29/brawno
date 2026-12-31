/// The few shapes the new pages are built from.
///
/// - Pills: [BigButton] (main: ink, second: quiet; one main to a page), [QuietAction] for the rest.
/// - Rows: [ValueRow], name and one quiet line, value at the right; no cards, no lines between.
/// - [StepButton] round minus and plus, [DayBars] the week, [PageTitle] and [PageHead] the top.
///
/// A target is at least 48, large words reflow (isBigText), and colours come from the theme.
library;

import 'dart:async';
import 'dart:math';

import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:material_ui/material_ui.dart';

/// Nothing, when the phone asks for less motion.
Duration motion(BuildContext context, int milliseconds) =>
    MediaQuery.disableAnimationsOf(context) ? Duration.zero : Duration(milliseconds: milliseconds);

/// Rises 12 into place as it appears. With no time it is there at once.
class Rise extends StatelessWidget {
  const Rise({super.key, required this.duration, required this.child});
  final Duration duration;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder(
    tween: Tween(begin: duration == Duration.zero ? 1.0 : 0.0, end: 1.0),
    duration: duration,
    curve: Curves.easeOut,
    builder: (context, part, child) => Opacity(
      opacity: part,
      child: Transform.translate(offset: Offset(0, 12 * (1 - part)), child: child),
    ),
    child: child,
  );
}

/// The orange button (one to a page), the soft one, the grey one on the rest's level, and the pale
/// one that pairs with the soft one at a rest.
enum BigKind { main, second, level, pale }

/// The large pill. It stands 16 from the sides of the page.
class BigButton extends StatefulWidget {
  const BigButton(
    this.label,
    this.onPressed, {
    super.key,
    this.kind = BigKind.main,
    this.tall = false,
    this.height,
    this.says,
  });

  /// Instead of 66, or of 76 for the tall one.
  final double? height;
  final String label;
  final VoidCallback? onPressed;
  final BigKind kind;

  /// The larger one of the workout.
  final bool tall;

  /// Read out instead of [label].
  final String? says;

  @override
  State<BigButton> createState() => _BigButtonState();
}

class _BigButtonState extends State<BigButton> {
  late final _states = WidgetStatesController()..addListener(_press);
  var _pressed = false;

  /// Only for a press: the button also tells, while it is being built, that it was turned off.
  void _press() {
    final pressed = _states.value.contains(WidgetState.pressed);
    if (pressed != _pressed) setState(() => _pressed = pressed);
  }

  @override
  void dispose() {
    _states.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (background, words) = switch (widget.kind) {
      BigKind.main => (c.hot, c.onHot),
      BigKind.pale => (c.ink, c.bg),
      BigKind.second => (c.up, c.ink),
      BigKind.level => (c.bg, c.ink),
    };
    return Transform.scale(
      scaleX: _pressed ? 0.98 : 1,
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.5,
        child: FilledButton(
          statesController: _states,
          onPressed: widget.onPressed,
          style: FilledButton.styleFrom(
            minimumSize: Size(double.infinity, widget.height ?? (widget.tall ? 76 : 66)),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.standard,
            shape: const StadiumBorder(),
            backgroundColor: background,
            foregroundColor: words,
            disabledBackgroundColor: c.up,
            disabledForegroundColor: c.dim,
            overlayColor: Colors.transparent,
            textStyle: AppType.weight(600, widget.tall ? 22 : 20).copyWith(height: 1.25),
            elevation: 0,
          ),
          child: Text(widget.label, semanticsLabel: widget.says, textAlign: TextAlign.center),
        ),
      ),
    );
  }
}

/// A second thing to do, written as words. Two in a row stand 32 apart: `Wrap(spacing: 32)`.
class QuietAction extends StatelessWidget {
  const QuietAction(
    this.label,
    this.onPressed, {
    super.key,
    this.says,
    this.glyph,
    this.small = false,
    this.centred = false,
  });
  final String label;
  final VoidCallback? onPressed;

  /// Read out instead of [label].
  final String? says;

  /// Drawn before [label], or after it for [Glyphs.forward].
  final Glyphs? glyph;

  /// The smaller words beside the day bars.
  final bool small;

  /// Under a button in the middle of the page: every line is in the middle too.
  final bool centred;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final words = Text(label, semanticsLabel: says, textAlign: centred ? TextAlign.center : null);
    final after = glyph == Glyphs.forward || glyph == Glyphs.list;
    final sign = glyph == null ? null : Glyph(glyph!, size: glyph == Glyphs.forward ? 16 : 20);
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        shape: const RoundedRectangleBorder(),
        alignment: centred ? Alignment.center : Alignment.centerLeft,
        foregroundColor: c.ink,
        disabledForegroundColor: c.dim,
        textStyle: AppType.weight(650, small ? 14 : 16),
      ),
      child: sign == null
          ? words
          : Row(
              mainAxisSize: MainAxisSize.min,
              spacing: glyph == Glyphs.forward ? 4 : 8,
              children: [
                if (!after) sign,
                Flexible(child: words),
                if (after) sign,
              ],
            ),
    );
  }
}

/// The top of a page over another: the way back, and at most one thing to do at the right, whose
/// last letter ends on the margin.
class PageHead extends StatelessWidget {
  const PageHead({super.key, this.action});
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 0, 24, 0),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56, minWidth: double.infinity),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        runAlignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          IconButton(
            tooltip: 'Back',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            icon: Glyph(Glyphs.back, color: context.colors.ink),
            onPressed: () => Navigator.maybePop(context),
          ),
          ?action,
        ],
      ),
    ),
  );
}

/// The mark of the one in use.
class ChosenMark extends StatelessWidget {
  const ChosenMark({super.key});

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 14,
    height: 14,
    child: DecoratedBox(
      decoration: ShapeDecoration(color: context.colors.ink, shape: const CircleBorder()),
    ),
  );
}

/// The title of a page, large and leaning, with at most one thing to do at its right.
class PageTitle extends StatelessWidget {
  const PageTitle(this.title, {super.key, this.action});
  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
    child: action == null
        ? Headline(title, AppType.question, header: true)
        : Row(
            spacing: 16,
            children: [
              Expanded(child: Headline(title, AppType.question, header: true)),
              action!,
            ],
          ),
  );
}

/// A row with a name and, at the right, how it is now. With large words that goes below.
class ValueRow extends StatelessWidget {
  const ValueRow(
    this.name, {
    super.key,
    this.value,
    this.under,
    this.onTap,
    this.forward = false,
    this.pale = false,
    this.side = 24,
  });

  /// The margin left and right; 0 where the page already has its own.
  final double side;
  final String name;
  final String? value, under;
  final VoidCallback? onTap;

  /// It leads to another page.
  final bool forward;

  /// Not to be had just now.
  final bool pale;

  @override
  Widget build(BuildContext context) {
    final dim = context.colors.dim;
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(name, style: AppType.weight(600, 19).copyWith(color: pale ? dim : null, height: 1.2)),
        if (under != null) Text(under!, style: AppType.small.copyWith(color: dim)),
      ],
    );
    final now = value == null ? null : Text(value!, style: AppType.weight(650, 16));
    // A long value takes a second line before it pushes the name away.
    final beside = value == null
        ? null
        : ConstrainedBox(
            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.55),
            child: Text(value!, textAlign: TextAlign.end, style: AppType.weight(650, 16)),
          );
    final end = forward ? Glyph(Glyphs.forward, size: 16, color: dim) : null;
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 78),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: side, vertical: 8),
        child: now != null && isBigText(context)
            ? Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [words, now],
              )
            : Row(
                spacing: 16,
                children: [
                  Expanded(child: words),
                  ?beside,
                  ?end,
                ],
              ),
      ),
    );
    // A width of its own, also where the page gives none.
    final wide = SizedBox(width: double.infinity, child: row);
    if (onTap == null) return MergeSemantics(child: wide);
    return MergeSemantics(
      child: Semantics(
        button: true,
        onTapHint: value == null ? null : 'change',
        child: InkWell(onTap: onTap, child: wide),
      ),
    );
  }
}

/// Minus or plus. Holding it repeats.
class StepButton extends StatefulWidget {
  const StepButton(this.glyph, this.says, this.onStep, {super.key, this.wide = false, this.onLevel = false});
  final Glyphs glyph;
  final String says;
  final VoidCallback? onStep;

  /// As wide as it is given, for large text.
  final bool wide;

  /// On the rest's level, where it is as dark as the page.
  final bool onLevel;

  @override
  State<StepButton> createState() => _StepButtonState();
}

class _StepButtonState extends State<StepButton> {
  Timer? _hold;
  var _repeated = false;

  void _stop() => _hold?.cancel();

  void _down() {
    _stop();
    _repeated = false;
    _hold = Timer(const Duration(milliseconds: 400), () {
      _repeated = true;
      widget.onStep?.call();
      _hold = Timer.periodic(const Duration(milliseconds: 125), (_) => widget.onStep?.call());
    });
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    void tap() {
      if (!_repeated) widget.onStep?.call();
      _repeated = false;
    }

    return Semantics(
      container: true,
      button: true,
      enabled: widget.onStep != null,
      label: widget.says,
      onTap: widget.onStep,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _down(),
        onTapUp: (_) => _stop(),
        onTapCancel: _stop,
        onTap: widget.onStep == null ? null : tap,
        child: DecoratedBox(
          decoration: ShapeDecoration(color: widget.onLevel ? c.bg : c.up, shape: const StadiumBorder()),
          child: SizedBox(
            width: widget.wide ? double.infinity : 62,
            height: 62,
            child: Center(child: Glyph(widget.glyph, color: widget.onStep == null ? c.dim : c.ink)),
          ),
        ),
      ),
    );
  }
}

/// How one set stands.
typedef Mark = ({bool warmup, bool done, bool current});

/// A mark for each set of an exercise, in one row that shrinks to fit.
class SetMarks extends StatelessWidget {
  const SetMarks(this.marks, {super.key});
  final List<Mark> marks;

  static const _wide = 44.0, _narrowest = 10.0, _gap = 5.0;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: LayoutBuilder(
      builder: (context, constraints) {
        // A warm-up set counts for half.
        final units = marks.fold(0.0, (sum, m) => sum + (m.warmup ? 0.5 : 1));
        final room = constraints.maxWidth - _gap * (marks.length - 1);
        final width = max(_narrowest, min(_wide, room / max(units, 1)));
        return Row(
          mainAxisSize: MainAxisSize.min,
          spacing: _gap,
          children: [for (final mark in marks) SetMark(mark, width: mark.warmup ? width / 2 : width)],
        );
      },
    ),
  );
}

class SetMark extends StatelessWidget {
  const SetMark(this.mark, {super.key, required this.width});
  final Mark mark;
  final double width;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AnimatedContainer(
      duration: motion(context, 160),
      width: width,
      height: 10,
      decoration: ShapeDecoration(
        color: mark.done
            ? c.hot
            : mark.current
            ? c.ink
            : c.planned,
        shape: const StadiumBorder(),
      ),
    );
  }
}

/// A day with a workout.
typedef DayBar = ({String day, bool done, bool today});

/// The week, as one button: a circle for each day with a workout and a dot for the others.
class DayBars extends StatelessWidget {
  const DayBars(this.days, {super.key, required this.onTap, this.filling, this.sun, this.big = false});
  final List<DayBar> days;

  /// Given on a sky, where the marks are drawn in its ink.
  final Color? sun;

  /// The larger week of a page of its own.
  final bool big;

  /// Null where the bars only show.
  final VoidCallback? onTap;

  /// The day whose workout was just finished, and how much of its bar is filled.
  final ({int bar, Animation<double> part})? filling;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final says = [
      'This week',
      for (final d in days)
        '${d.day} ${d.done
            ? 'done'
            : d.today
            ? 'today'
            : 'to do'}',
    ].join(', ');
    Widget circle(double size, Color? color, {BorderSide side = BorderSide.none, Widget? child}) => Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: color,
        shape: CircleBorder(side: side),
      ),
      child: child,
    );
    final size = big ? 42.0 : 32.0;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final (done_, onDone) = dark ? (c.hot, c.onHot) : (c.ink, c.bg);
    // A day without training is a small dot; [i] is where the day is in [days].
    Widget mark(int i) {
      if (i < 0) return circle(6, sun == null ? c.up2 : c.ink);
      final d = days[i];
      final tick = Glyph(Glyphs.check, size: size / 2, stroke: 3.2, color: onDone);
      // Today is filled and ringed, a day to come is only ringed.
      Widget toCome() => d.today
          ? circle(size, sun == null ? c.hot : c.bg, side: BorderSide(color: c.ink, width: 3))
          : circle(size, null, side: BorderSide(color: sun == null ? c.planned : c.ink, width: 2.5));
      if (!d.done) return toCome();
      final done = circle(size, done_, child: tick);
      final part = filling?.bar == i ? filling!.part : null;
      if (part == null) return done;
      return AnimatedBuilder(
        animation: part,
        builder: (context, _) => Stack(
          children: [
            toCome(),
            ClipRect(clipper: _FromLeft(part.value), child: done),
          ],
        ),
      );
    }

    return Semantics(
      container: true,
      button: onTap != null,
      label: says,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            // Larger words than this would not fit even as one letter.
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.4,
              child: LayoutBuilder(
                builder: (context, box) {
                  // Three letters, or one for every day where the widest has no room. The screen reader
                  // hears the whole names either way.
                  final room = box.maxWidth / weekdayNames.length - 2;
                  final painter = TextPainter(
                    textDirection: TextDirection.ltr,
                    textScaler: MediaQuery.textScalerOf(context),
                  );
                  var letters = 3;
                  for (final day in weekdayNames) {
                    painter
                      ..text = TextSpan(
                        text: day.substring(0, 3),
                        style: DefaultTextStyle.of(context).style.merge(AppType.weight(600, 13)),
                      )
                      ..layout();
                    if (painter.width > room) letters = 1;
                  }
                  painter.dispose();
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final day in weekdayNames)
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 4,
                            children: [
                              SizedBox(
                                height: size,
                                child: Center(child: mark(days.indexWhere((d) => d.day == day))),
                              ),
                              Text(
                                day.substring(0, letters),
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.visible,
                                style: AppType.weight(600, 13),
                              ),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FromLeft extends CustomClipper<Rect> {
  const _FromLeft(this.part);
  final double part;

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * part, size.height);

  @override
  bool shouldReclip(_FromLeft old) => old.part != part;
}

/// The rest's level: it fills the page from below, its upper edge rising to the right.
class Level extends StatelessWidget {
  const Level(this.height, {super.key});
  final double height;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: AnimatedContainer(
      duration: motion(context, 160),
      curve: Curves.easeOut,
      height: height,
      width: double.infinity,
      child: ClipPath(
        clipper: const _Rising(),
        child: ColoredBox(color: context.colors.up2),
      ),
    ),
  );
}

class _Rising extends CustomClipper<Path> {
  const _Rising();

  @override
  Path getClip(Size size) => Path()
    ..addPolygon([
      Offset(0, min(44, size.height)),
      Offset(size.width, 0),
      Offset(size.width, size.height),
      Offset(0, size.height),
    ], true);

  @override
  bool shouldReclip(_Rising old) => false;
}

/// The thin signs of the frames, drawn on a grid of 24.
enum Glyphs { check, down, forward, back, minus, plus, list, undo, erase }

class Glyph extends StatelessWidget {
  const Glyph(this.glyph, {super.key, this.size = 24, this.stroke = 2, this.color});
  final Glyphs glyph;
  final double size, stroke;
  final Color? color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _GlyphPainter(glyph, stroke, color ?? IconTheme.of(context).color ?? context.colors.ink),
  );
}

class _GlyphPainter extends CustomPainter {
  _GlyphPainter(this.glyph, this.stroke, this.color);
  final Glyphs glyph;
  final double stroke;
  final Color color;

  static Path _path(Glyphs glyph) {
    final p = Path();
    void line(List<double> at) {
      p.moveTo(at[0], at[1]);
      for (var i = 2; i < at.length; i += 2) {
        p.lineTo(at[i], at[i + 1]);
      }
    }

    switch (glyph) {
      case Glyphs.check:
        line([5, 12.5, 9.5, 17, 19, 7.5]);
      case Glyphs.down:
        line([6, 9, 12, 15, 18, 9]);
      case Glyphs.forward:
        line([9, 6, 15, 12, 9, 18]);
      case Glyphs.back:
        line([15, 6, 9, 12, 15, 18]);
      case Glyphs.minus:
        line([6, 12, 18, 12]);
      case Glyphs.plus:
        line([6, 12, 18, 12]);
        line([12, 6, 12, 18]);
      case Glyphs.list:
        line([5, 7, 19, 7]);
        line([5, 12, 19, 12]);
        line([5, 17, 14, 17]);
      case Glyphs.undo:
        line([9, 7, 4, 12, 9, 17]);
        p
          ..moveTo(4, 12)
          ..lineTo(14, 12)
          ..arcToPoint(const Offset(14, 22), radius: const Radius.circular(5));
      case Glyphs.erase:
        p.addPolygon(const [Offset(9, 6), Offset(20, 6), Offset(20, 18), Offset(9, 18), Offset(3, 12)], true);
        line([12, 10, 16, 14]);
        line([16, 10, 12, 14]);
    }
    return p;
  }

  @override
  void paint(Canvas canvas, Size size) => canvas
    ..scale(size.width / 24)
    ..drawPath(
      _path(glyph),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

  @override
  bool shouldRepaint(_GlyphPainter old) => old.glyph != glyph || old.stroke != stroke || old.color != color;
}

/// A code in groups of four, easier to read out. The field that takes it drops the spaces.
String codeGroups(String code) =>
    [for (var i = 0; i < code.length; i += 4) code.substring(i, i + 4 > code.length ? code.length : i + 4)].join(' ');

/// A code as the screen reader says it, letter by letter.
String codeSays(String code) => 'Code ${code.split('').join(' ')}';

/// A code to read out, as large as fits on one line.
class BigCode extends StatelessWidget {
  const BigCode(this.code, {super.key});
  final String code;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Headline(
        codeGroups(code),
        AppType.sheet.copyWith(fontSize: 40, letterSpacing: 0, color: context.colors.ink),
        semanticsLabel: codeSays(code),
      ),
    ),
  );
}
