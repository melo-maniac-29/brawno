/// The few shapes the new pages are built from.
///
/// - [Band]: the one action of a page, from edge to edge at the bottom. [Figure]: a big number with its unit.
/// - Buttons: [BigButton] (main: orange, inside a sheet; else quiet), [QuietAction] for a third thing.
/// - Rows: [ValueRow], name and one quiet line, value at the right; a hairline above, no boxes.
/// - [StepButton] minus and plus, [DayBars] the week, [PageTitle] and [PageHead] the top, [Glyph] the icons.
///
/// A target is at least 48, large words reflow (isBigText), and colours come from the theme.
library;

import 'dart:async';
import 'dart:math';

import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/week/week.dart' show today;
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

/// The one thing to do on a page: a band in the action's colour from edge to edge, down to the bottom of
/// the screen, its word narrow and heavy at the left and a sign at the right. Either thumb finds it without
/// looking. [tall] is the band of a set, a quarter of the screen.
class Band extends StatefulWidget {
  const Band(
    this.label,
    this.onPressed, {
    super.key,
    this.says,
    this.above,
    this.glyph = Glyphs.arrow,
    this.tall = false,
    this.edge = true,
  });
  final String label;
  final VoidCallback? onPressed;

  /// Read out instead of [label].
  final String? says;

  /// One short line over the word: what follows the tap.
  final String? above;

  /// The sign at the right; none for a band that only closes.
  final Glyphs? glyph;
  final bool tall;

  /// Whether it is the last thing on the screen and so reaches under the phone's own bar.
  final bool edge;

  /// As high as it is without the phone's bar under it.
  static double heightOf(BuildContext context, {bool tall = false}) {
    final screen = MediaQuery.sizeOf(context).height;
    return tall && !_low(context) ? (screen * 0.24).clamp(108.0, 200.0) : (screen < 600 ? 72 : 92);
  }

  /// On a low screen or with large words the band is one line: the page above it needs the room.
  static bool _low(BuildContext context) => MediaQuery.sizeOf(context).height < 700 || isBigText(context);

  @override
  State<Band> createState() => _BandState();
}

class _BandState extends State<Band> {
  var _pressed = false;

  void _press(bool pressed) => setState(() => _pressed = pressed);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final on = widget.onPressed != null;
    final (ground, ink) = on ? (c.hot, c.onHot) : (c.up, c.dim);
    final height = Band.heightOf(context, tall: widget.tall);
    final tall = widget.tall && !Band._low(context);
    final above = Band._low(context) ? null : widget.above;
    final below = widget.edge ? MediaQuery.paddingOf(context).bottom : 0.0;
    // A page that keeps clear of the phone's bar itself leaves a strip under the band: the colour goes on
    // down through it. Under the tabs nothing of that is seen.
    // Asked of the screen itself: a SafeArea has taken the inset out of what the page is told.
    final view = View.of(context);
    final under = widget.edge && below == 0 ? view.viewPadding.bottom / view.devicePixelRatio : 0.0;
    final style = (tall ? AppType.bandTall : AppType.band).copyWith(color: ink);
    // The word fills the band; a long one gets smaller and stays on its line.
    final word = height - 26 - (above == null ? 0 : 24);
    final sign = tall ? min(64.0, height * 0.32) : 40.0;
    return Semantics(
      container: true,
      button: true,
      enabled: on,
      label: widget.says ?? [?widget.above, widget.label].join(', '),
      onTap: widget.onPressed,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onPressed,
        onTapDown: on ? (_) => _press(true) : null,
        onTapUp: on ? (_) => _press(false) : null,
        onTapCancel: on ? () => _press(false) : null,
        child: CustomPaint(
          key: const ValueKey('band ground'),
          painter: _Ground(_pressed ? Color.lerp(ground, ink, 0.1)! : ground, under),
          child: Padding(
            padding: EdgeInsets.fromLTRB(24, 6, 24, (tall ? 20 : 16) + below),
            child: SizedBox(
              height: height - 6 - (tall ? 20 : 16),
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.3,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  spacing: 12,
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (above != null)
                            Text(
                              above,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppType.weight(600, 15).copyWith(color: ink, height: 20 / 15),
                            ),
                          ConstrainedBox(
                            constraints: BoxConstraints(maxHeight: word),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.bottomLeft,
                              child: Text(
                                widget.label,
                                maxLines: 1,
                                softWrap: false,
                                textScaler: TextScaler.noScaling,
                                style: style,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (widget.glyph != null)
                      Padding(
                        padding: EdgeInsets.only(bottom: tall ? 6 : 2),
                        child: Glyph(widget.glyph!, size: sign, stroke: 2.6, color: ink),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The colour of a band, and of what lies under it down to the screen's edge.
class _Ground extends CustomPainter {
  const _Ground(this.color, this.under);
  final Color color;
  final double under;

  @override
  void paint(Canvas canvas, Size size) =>
      canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height + under), Paint()..color = color);

  @override
  bool shouldRepaint(_Ground old) => old.color != color || old.under != under;
}

/// A big figure with its unit at the foot of its digits, never apart from them. [under] is a second,
/// quieter line of the unit ("workouts", "since May").
class Figure extends StatelessWidget {
  const Figure(this.text, {super.key, this.unit, this.under, this.size = 124, this.says});
  final String text;
  final String? unit, under, says;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // Beside the largest figures the unit is two lines of its own; beside a set's it is one quiet word.
    final strong = under != null;
    final words = AppType.weight(strong ? 700 : 600, size >= 100 ? (strong ? 20 : 24) : 17).copyWith(height: 1.2);
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      spacing: size * 0.06,
      children: [
        // Huge already: large words leave the figure be, and its unit grows.
        Flexible(child: MediaQuery.withNoTextScaling(child: Headline(text, AppType.figure(size)))),
        if (unit != null)
          Flexible(
            child: Padding(
              // The digits stand a little above the foot of their line.
              padding: EdgeInsets.only(bottom: size * 0.03),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(unit!, style: words.copyWith(color: strong ? c.ink : c.dim)),
                  if (under != null)
                    Text(
                      under!,
                      style: words.copyWith(color: c.dim, fontVariations: const [FontVariation('wght', 500)]),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
    return says == null ? row : Semantics(container: true, label: says, excludeSemantics: true, child: row);
  }
}

/// Marks the foot of a page, where the main [BigButton] is drawn as the [Band].
class AtFoot extends InheritedWidget {
  const AtFoot({super.key, required super.child});

  @override
  bool updateShouldNotify(AtFoot old) => false;
}

/// The orange button (one to a page) and the quiet ones; the names say where a quiet one stands.
/// [ink] is the filled black one of a row in a list, where the page's orange is its band.
enum BigKind { main, second, level, pale, ink }

/// The large button, 56 high. It stands 24 from the sides of the page.
class BigButton extends StatefulWidget {
  const BigButton(
    this.label,
    this.onPressed, {
    super.key,
    this.kind = BigKind.main,
    this.height = 56,
    this.says,
    this.above,
    this.glyph = Glyphs.arrow,
    this.tall = false,
  });

  /// As the [Band] at the foot of a page: the line over its word, its sign, and whether it is the tall one.
  final String? above;
  final Glyphs? glyph;
  final bool tall;

  final double height;
  final String label;
  final VoidCallback? onPressed;
  final BigKind kind;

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
    if (widget.kind == BigKind.main && context.getInheritedWidgetOfExactType<AtFoot>() != null) {
      return Band(
        widget.label,
        widget.onPressed,
        says: widget.says,
        above: widget.above,
        glyph: widget.glyph,
        tall: widget.tall,
      );
    }
    final (background, words) = switch (widget.kind) {
      BigKind.main => (c.hot, c.onHot),
      BigKind.ink => (c.ink, c.bg),
      _ => (c.up, c.ink),
    };
    return Transform.scale(
      scaleX: _pressed ? 0.98 : 1,
      child: FilledButton(
        statesController: _states,
        onPressed: widget.onPressed,
        style: FilledButton.styleFrom(
          minimumSize: Size(double.infinity, widget.height),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.standard,
          shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(16))),
          backgroundColor: background,
          foregroundColor: words,
          disabledBackgroundColor: c.up,
          disabledForegroundColor: c.dim,
          overlayColor: Colors.transparent,
          textStyle: AppType.weight(700, 17).copyWith(height: 24 / 17),
          elevation: 0,
        ),
        child: Text(widget.label, semanticsLabel: widget.says, textAlign: TextAlign.center),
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
        // Under a button it steps back.
        foregroundColor: centred ? c.dim : c.ink,
        disabledForegroundColor: c.dim,
        textStyle: AppType.weight(600, small ? 13 : 15),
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

/// The one thing to do at the top right of a page without a way back.
class PageAction extends StatelessWidget {
  const PageAction(this.action, {super.key});
  final Widget action;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 56),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Align(alignment: Alignment.centerRight, heightFactor: 1, child: action),
    ),
  );
}

/// The top of a page over another: the way back, and at most one thing to do at the right, whose
/// last letter ends on the margin.
class PageHead extends StatelessWidget {
  const PageHead({super.key, this.action});
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 24, 0),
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
  Widget build(BuildContext context) => Glyph(Glyphs.check, size: 20, color: context.colors.ink);
}

/// The title of a page, large, with at most one thing to do at its right.
class PageTitle extends StatelessWidget {
  const PageTitle(this.title, {super.key, this.action});
  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
    child: action == null
        ? Headline(title, AppType.question, header: true)
        // With large words what is to do goes below.
        : SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 16,
              children: [Headline(title, AppType.question, header: true), action!],
            ),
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
    this.line = true,
  });

  /// The hairline over it; not over the first row of a sheet.
  final bool line;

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
        Text(name, style: AppType.list.copyWith(color: pale ? dim : null)),
        if (under != null) Text(under!, style: AppType.small.copyWith(color: dim)),
      ],
    );
    final now = value == null ? null : Text(value!, style: AppType.list);
    // A long value takes a second line before it pushes the name away.
    final beside = value == null
        ? null
        : ConstrainedBox(
            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.55),
            child: Text(value!, textAlign: TextAlign.end, style: AppType.list),
          );
    final end = forward ? Glyph(Glyphs.forward, size: 16, color: dim) : null;
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 64),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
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
    // A width of its own, also where the page gives none. The hairline keeps to the margins.
    final wide = Container(
      width: double.infinity,
      margin: EdgeInsets.symmetric(horizontal: side),
      decoration: BoxDecoration(
        border: line ? Border(top: BorderSide(color: context.colors.line)) : null,
      ),
      child: row,
    );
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

/// Minus or plus, 52 square. Holding it repeats.
class StepButton extends StatefulWidget {
  const StepButton(this.glyph, this.says, this.onStep, {super.key, this.wide = false});
  final Glyphs glyph;
  final String says;
  final VoidCallback? onStep;

  /// As wide as it is given, for large text.
  final bool wide;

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
          decoration: BoxDecoration(color: c.up, borderRadius: BorderRadius.circular(16)),
          child: SizedBox(
            width: widget.wide ? double.infinity : 52,
            height: 52,
            child: Center(child: Glyph(widget.glyph, stroke: 1.8, color: widget.onStep == null ? c.dim : c.ink)),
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
            ? c.ink
            : mark.current
            ? c.planned
            : c.up2,
        shape: const StadiumBorder(),
      ),
    );
  }
}

/// A day with a workout.
typedef DayBar = ({String day, bool done, bool today});

/// The week, as one button: each day's letter over its date, a tick where a workout was done, training
/// days heavy in ink, rest days grey, and today an ink square.
class DayBars extends StatelessWidget {
  const DayBars(this.days, {super.key, required this.onTap, this.from, this.filling});
  final List<DayBar> days;

  /// The week's first day, for the dates. Without it a training day is a dot and a rest day a line.
  final DateTime? from;

  /// Null where the bars only show.
  final VoidCallback? onTap;

  /// The day whose workout was just finished, and how much of its tick is drawn.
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
    final on = today(), todays = weekdayNames[on.weekday - 1];
    final column = [
      for (final (i, name) in weekdayNames.indexed)
        () {
          final at = days.indexWhere((d) => d.day == name);
          final d = at < 0 ? null : days[at];
          final now = d?.today ?? (from != null && name == todays && _sameWeek(from!, on));
          final date = from == null ? null : DateTime(from!.year, from!.month, from!.day + i).day;
          // On today's square stands the colour of the page.
          final ink = now ? c.bg : (d != null ? c.ink : c.dim);
          Widget mark = date != null
              ? Text(
                  '$date',
                  maxLines: 1,
                  softWrap: false,
                  style: AppType.weight(now || d != null ? 800 : 500, 17).copyWith(color: ink),
                )
              : Container(
                  width: d == null ? 8 : 6,
                  height: d == null ? 1.5 : 6,
                  decoration: BoxDecoration(color: d == null ? (now ? c.bg : c.planned) : ink),
                );
          if (d != null && d.done) {
            final tick = Glyph(Glyphs.check, size: 22, stroke: 2.6, color: ink);
            final part = filling?.bar == at ? filling!.part : null;
            mark = part == null
                ? tick
                : AnimatedBuilder(
                    animation: part,
                    builder: (context, _) => ClipRect(clipper: _FromLeft(part.value), child: tick),
                  );
          }
          final cell = SizedBox.square(
            dimension: 38,
            child: Center(
              child: FittedBox(fit: BoxFit.scaleDown, child: mark),
            ),
          );
          return SizedBox(
            width: 38,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    name.substring(0, 1),
                    style: AppType.weight(600, 13).copyWith(height: 16 / 13, color: now ? c.ink : c.dim),
                  ),
                ),
                if (now)
                  DecoratedBox(
                    key: const ValueKey('today'),
                    decoration: BoxDecoration(color: c.ink, borderRadius: BorderRadius.circular(11)),
                    child: cell,
                  )
                else
                  cell,
              ],
            ),
          );
        }(),
    ];

    return Semantics(
      container: true,
      button: onTap != null,
      label: says,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        // Larger than this a date would not fit its column; the screen reader hears the days.
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.3,
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: column),
        ),
      ),
    );
  }

  static bool _sameWeek(DateTime from, DateTime on) {
    final days = on.difference(from).inDays;
    return days >= 0 && days < 7;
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

/// The icons: a grid of 24, one line of 1.6 with round ends, nothing filled.
enum Glyphs {
  check,
  down,
  forward,
  arrow,
  back,
  minus,
  plus,
  list,
  undo,
  erase,
  today,
  plans,
  friends,
  you,
  settings,
  addPerson,
  removePerson,
  share,
  more,
  search,
  close,
  play,
  link,
  flag,
  block,
  bin,
  drag,
  home,
  gym,
  gentle,
}

class Glyph extends StatelessWidget {
  const Glyph(this.glyph, {super.key, this.size = 24, this.stroke = 1.6, this.color});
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

    void ring(double x, double y, double r) => p.addOval(Rect.fromCircle(center: Offset(x, y), radius: r));
    void box(double x, double y, double w, double h, double r) =>
        p.addRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r)));

    switch (glyph) {
      case Glyphs.check:
        line([5.5, 12.5, 10, 17, 18.5, 8]);
      case Glyphs.down:
        line([6, 9, 12, 15, 18, 9]);
      case Glyphs.forward:
        line([9, 6, 15, 12, 9, 18]);
      case Glyphs.back:
        line([15, 6, 9, 12, 15, 18]);
      case Glyphs.arrow:
        line([5, 12, 19, 12]);
        line([13, 6, 19, 12, 13, 18]);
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
      case Glyphs.today:
        box(4, 5.5, 16, 14.5, 3.5);
        line([4, 10.5, 20, 10.5]);
        line([8.5, 3.5, 8.5, 7]);
        line([15.5, 3.5, 15.5, 7]);
      case Glyphs.plans:
        for (final y in [7.0, 12.0, 17.0]) {
          line([9.5, y, 19.5, y]);
          ring(5, y, 0.3);
        }
      case Glyphs.friends:
        ring(9, 8.5, 3.25);
        p
          ..moveTo(3, 19.5)
          ..cubicTo(3.3, 16.2, 5.7, 14, 9, 14)
          ..cubicTo(12.3, 14, 14.7, 16.2, 15, 19.5)
          ..moveTo(15.2, 5.6)
          ..cubicTo(18.4, 6.2, 18.9, 10.6, 15.8, 11.5)
          ..moveTo(17.5, 14.4)
          ..cubicTo(19.5, 15.1, 20.8, 16.9, 21, 19.5);
      case Glyphs.you:
        ring(12, 8.5, 3.5);
        p
          ..moveTo(5, 20)
          ..cubicTo(5.4, 16.4, 8.2, 14, 12, 14)
          ..cubicTo(15.8, 14, 18.6, 16.4, 19, 20);
      case Glyphs.settings:
        line([4, 8, 13, 8]);
        line([17, 8, 20, 8]);
        line([4, 16, 7, 16]);
        line([11, 16, 20, 16]);
        ring(15, 8, 2);
        ring(9, 16, 2);
      case Glyphs.addPerson || Glyphs.removePerson:
        ring(10, 8.5, 3.25);
        p
          ..moveTo(4, 19.5)
          ..cubicTo(4.3, 16.2, 6.7, 14, 10, 14)
          ..cubicTo(11.4, 14, 12.6, 14.4, 13.6, 15.1);
        line([15, 16.5, 21, 16.5]);
        if (glyph == Glyphs.addPerson) line([18, 13.5, 18, 19.5]);
      case Glyphs.share:
        line([12, 14.5, 12, 4]);
        line([8, 7.5, 12, 3.5, 16, 7.5]);
        p
          ..moveTo(5, 12)
          ..lineTo(5, 17.5)
          ..quadraticBezierTo(5, 20, 7.5, 20)
          ..lineTo(16.5, 20)
          ..quadraticBezierTo(19, 20, 19, 17.5)
          ..lineTo(19, 12);
      case Glyphs.more:
        for (final x in [6.0, 12.0, 18.0]) {
          ring(x, 12, 0.4);
        }
      case Glyphs.search:
        ring(11, 11, 6);
        line([15.5, 15.5, 20, 20]);
      case Glyphs.close:
        line([6, 6, 18, 18]);
        line([18, 6, 6, 18]);
      case Glyphs.play:
        p.addPolygon(const [Offset(8, 5.5), Offset(18.5, 12), Offset(8, 18.5)], true);
      case Glyphs.link:
        p
          ..moveTo(10, 14)
          ..cubicTo(8.5, 12.5, 8.5, 10.5, 10, 9)
          ..lineTo(13, 6)
          ..cubicTo(16, 3, 21, 8, 18, 11)
          ..lineTo(16.5, 12.5)
          ..moveTo(14, 10)
          ..cubicTo(15.5, 11.5, 15.5, 13.5, 14, 15)
          ..lineTo(11, 18)
          ..cubicTo(8, 21, 3, 16, 6, 13)
          ..lineTo(7.5, 11.5);
      case Glyphs.flag:
        line([6, 21, 6, 4, 18, 4, 15, 8.5, 18, 13, 6, 13]);
      case Glyphs.block:
        ring(12, 12, 8);
        line([6.4, 6.4, 17.6, 17.6]);
      case Glyphs.bin:
        line([5, 7, 19, 7]);
        line([9.5, 7, 9.5, 4.5, 14.5, 4.5, 14.5, 7]);
        line([7, 7, 8, 20, 16, 20, 17, 7]);
      case Glyphs.drag:
        line([5, 9, 19, 9]);
        line([5, 15, 19, 15]);
      case Glyphs.home:
        line([4, 11, 12, 4, 20, 11]);
        line([6, 9.5, 6, 20, 18, 20, 18, 9.5]);
      case Glyphs.gym:
        line([4, 9.5, 4, 14.5]);
        line([7.5, 7, 7.5, 17]);
        line([7.5, 12, 16.5, 12]);
        line([16.5, 7, 16.5, 17]);
        line([20, 9.5, 20, 14.5]);
      case Glyphs.gentle:
        ring(12, 5.5, 2);
        line([5, 10, 19, 10]);
        line([12, 10, 12, 15, 8, 20]);
        line([12, 15, 16, 20]);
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
