import 'dart:async';
import 'dart:math';

import 'package:fit_app/ui/shapes.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

/// The one big action on a screen.
class MainButton extends StatelessWidget {
  const MainButton(this.label, this.onPressed, {super.key, this.icon});
  final String label;
  final VoidCallback? onPressed;

  /// Drawn before [label].
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        minimumSize: const Size(double.infinity, 60),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        shape: const SlantBorder(),
        backgroundColor: c.ink,
        foregroundColor: c.bg,
        disabledBackgroundColor: c.up2,
        disabledForegroundColor: c.dim,
        textStyle: Theme.of(context).textTheme.titleLarge,
        elevation: 0,
      ),
      child: _withIcon(icon, Text(label, textAlign: TextAlign.center)),
    );
  }
}

/// [label] with [icon] before it, when there is one.
Widget _withIcon(IconData? icon, Widget label) => icon == null
    ? label
    : Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          Icon(icon),
          Flexible(child: label),
        ],
      );

/// A smaller control beside the main one: steppers, rest time, swaps.
class SideButton extends StatelessWidget {
  const SideButton(this.label, this.onPressed, {super.key, this.semanticLabel, this.leading});
  final String label;
  final VoidCallback? onPressed;

  /// Drawn before [label].
  final IconData? leading;

  /// What a screen reader says when [label] is only a sign.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        shape: const SlantBorder(),
        backgroundColor: c.up2,
        foregroundColor: c.ink,
        disabledBackgroundColor: c.up2,
        disabledForegroundColor: c.dim,
        textStyle: Theme.of(context).textTheme.titleMedium,
        elevation: 0,
      ),
      child: _withIcon(leading, Text(label, semanticsLabel: semanticLabel, textAlign: TextAlign.center)),
    );
  }
}

/// A slanted button on the page: 40 px to the eye, 48 to the finger.
class SlantButton extends StatelessWidget {
  const SlantButton(
    this.label,
    this.onPressed, {
    super.key,
    this.icon,
    this.semanticLabel,
    this.chosen,
    this.small = false,
    this.wide = false,
  });
  final String label;
  final VoidCallback? onPressed;

  /// Drawn before [label].
  final IconData? icon;

  /// What a screen reader says when [label] is too short on its own.
  final String? semanticLabel;

  /// One of several choices: whether it is the one. The chosen one is solid.
  final bool? chosen;

  /// The smaller words of a row of choices.
  final bool small;

  /// Across the whole width.
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final solid = chosen ?? false;
    final button = FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        minimumSize: Size(wide ? double.infinity : 48, 40),
        tapTargetSize: MaterialTapTargetSize.padded,
        padding: EdgeInsets.symmetric(horizontal: small ? 16 : 20, vertical: 8),
        shape: const SlantBorder(),
        backgroundColor: solid ? c.ink : c.up2,
        foregroundColor: solid ? c.bg : c.ink,
        textStyle: Theme.of(context).textTheme.labelLarge!
            .copyWith(fontSize: small ? 14 : 15, fontWeight: FontWeight.w700),
        elevation: 0,
      ),
      child: _withIcon(icon, Text(label, semanticsLabel: semanticLabel, textAlign: TextAlign.center)),
    );
    if (chosen == null) return button;
    return Semantics(selected: solid, inMutuallyExclusiveGroup: true, child: button);
  }
}

/// A secondary action written as plain text.
class TextAction extends StatelessWidget {
  const TextAction(
    this.label,
    this.onPressed, {
    super.key,
    this.danger = false,
    this.end = false,
    this.center = false,
    this.icon,
  });
  final String label;
  final VoidCallback? onPressed;
  final bool danger;

  /// At the right edge of the page, so the words line up with it.
  final bool end;

  /// Alone in the middle, under the main button.
  final bool center;

  /// Drawn before [label].
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: EdgeInsets.zero,
        shape: const RoundedRectangleBorder(),
        alignment: center
            ? Alignment.center
            : end
            ? Alignment.centerRight
            : Alignment.centerLeft,
        foregroundColor: danger ? c.hotText : c.ink,
        disabledForegroundColor: c.dim,
        textStyle: Theme.of(context).textTheme.labelLarge,
      ),
      child: _withIcon(icon, Text(label, textAlign: center ? TextAlign.center : null)),
    );
  }
}

/// Swallows taps for a moment after appearing, so the second tap of a double
/// tap does not press whatever took the place of the first button.
class Settle extends StatefulWidget {
  const Settle({super.key, required this.child});
  final Widget child;

  static const time = Duration(milliseconds: 350);

  @override
  State<Settle> createState() => _SettleState();
}

class _SettleState extends State<Settle> {
  late final Timer _timer = Timer(Settle.time, () => setState(() {}));

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AbsorbPointer(absorbing: _timer.isActive, child: widget.child);
}

/// The mark and the name, at the top of the first screens.
class Brand extends StatelessWidget {
  const Brand({super.key});

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.headlineSmall!.copyWith(fontSize: 22, fontStyle: FontStyle.normal);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
      child: Semantics(
        header: true,
        child: Row(
          spacing: 8,
          children: [
            const BrandMark(),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('brawno', style: style),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One exercise: the still picture at once, with its moving loop over it.
///
/// The loop is paused while off screen, covered, or in a disabled [TickerMode].
/// The still stays when [moving] is false, the phone asks for less motion, or
/// there is no loop file.
class ExerciseImage extends StatefulWidget {
  const ExerciseImage(this.id, {super.key, this.height, this.moving = true, this.large = false});
  final String id;
  final double? height;
  final bool moving;

  /// Shown big, so the sharper loop is used if this exercise has one.
  final bool large;

  @override
  State<ExerciseImage> createState() => _ExerciseImageState();
}

class _ExerciseImageState extends State<ExerciseImage> {
  @override
  Widget build(BuildContext context) {
    final still = Image.asset(
      'assets/thumbs/${widget.id}.webp',
      height: widget.height,
      fit: BoxFit.contain,
      alignment: Alignment.bottomCenter,
      // Custom exercises and missing pictures show an empty ring.
      errorBuilder: (context, _, _) => SizedBox.square(
        dimension: widget.height ?? 48,
        child: Center(
          child: Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: context.colors.line, width: 2),
            ),
          ),
        ),
      ),
    );
    if (!widget.moving || MediaQuery.disableAnimationsOf(context)) return still;

    Widget layers(Widget? loop, {required bool playing}) => Stack(
      // The still alone decides the size, so nothing jumps when the loop starts.
      fit: StackFit.passthrough,
      children: [
        Visibility(visible: !playing, maintainSize: true, maintainAnimation: true, maintainState: true, child: still),
        if (loop != null) Positioned.fill(key: const ValueKey('loop'), child: loop),
      ],
    );

    return OnScreen(
      builder: (context, onScreen) => TickerMode(
        // Image stops asking for frames while tickers are off.
        enabled: onScreen && (ModalRoute.isCurrentOf(context) ?? true),
        child: _loop(
          widget.large ? 'assets/loops_large' : 'assets/loops',
          layers,
          otherwise: widget.large
              ? _loop('assets/loops', layers, otherwise: layers(null, playing: false))
              : layers(null, playing: false),
        ),
      ),
    );
  }

  Widget _loop(
    String folder,
    Widget Function(Widget? loop, {required bool playing}) layers, {
    required Widget otherwise,
  }) => Image.asset(
    '$folder/${widget.id}.webp',
    fit: BoxFit.contain,
    alignment: Alignment.bottomCenter,
    excludeFromSemantics: true,
    gaplessPlayback: true,
    frameBuilder: (_, loop, frame, _) => layers(loop, playing: frame != null),
    errorBuilder: (_, _, _) => otherwise,
  );
}

/// Tells [builder] whether any of this widget is on the screen. Scrolling pages
/// that are not lazy keep their off-screen children alive, so those must be told.
class OnScreen extends StatefulWidget {
  const OnScreen({super.key, required this.builder, this.initially = true});

  /// The answer until the first look. False for what is costly to make for nothing.
  final bool initially;
  final Widget Function(BuildContext context, bool onScreen) builder;

  @override
  State<OnScreen> createState() => _OnScreenState();
}

class _OnScreenState extends State<OnScreen> {
  final _scrolls = <ScrollableState>[];
  late var _onScreen = widget.initially;
  var _checking = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _unlisten();
    // Every scrollable above, for a sideways row inside a scrolling page.
    for (var above = Scrollable.maybeOf(context); above != null; above = Scrollable.maybeOf(above.context)) {
      above.position.addListener(_check);
      _scrolls.add(above);
    }
  }

  @override
  void dispose() {
    _unlisten();
    super.dispose();
  }

  void _unlisten() {
    for (final scroll in _scrolls) {
      scroll.position.removeListener(_check);
    }
    _scrolls.clear();
  }

  /// Looks where this is after the frame has been laid out.
  void _check() {
    if (_checking) return;
    _checking = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checking = false;
      if (!mounted) return;
      final box = context.findRenderObject() as RenderBox;
      // A part of a list kept while scrolled away can be built without ever being laid out.
      if (!box.hasSize) {
        if (_onScreen) setState(() => _onScreen = false);
        return;
      }
      final here = box.localToGlobal(Offset.zero) & box.size;
      bool shows(BuildContext view) {
        final list = view.findRenderObject() as RenderBox;
        return here.overlaps(list.localToGlobal(Offset.zero) & list.size);
      }

      // Scrolled out of its own list counts too, also when the list is not the whole screen.
      final onScreen =
          here.overlaps(Offset.zero & MediaQuery.sizeOf(context)) &&
          _scrolls.every((scroll) => !scroll.mounted || shows(scroll.context));
      if (onScreen != _onScreen) setState(() => _onScreen = onScreen);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_scrolls.isNotEmpty) _check();
    return widget.builder(context, _onScreen);
  }
}

/// Several exercises standing on one floor. Figures shrink when there are many.
class ExerciseLine extends StatelessWidget {
  const ExerciseLine(
    this.ids, {
    super.key,
    this.height = 168,
    this.faded = const {},
    this.padding = const EdgeInsets.symmetric(horizontal: 24),
  });
  final List<String> ids;
  final double height;
  final EdgeInsetsGeometry padding;

  /// Those that were not done, drawn faintly.
  final Set<String> faded;

  @override
  Widget build(BuildContext context) => Container(
    height: height,
    padding: padding,
    child: Row(
      // One or two would stand lost at the far sides.
      mainAxisAlignment: ids.length < 3 ? MainAxisAlignment.start : MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.end,
      spacing: ids.length < 3 ? 32 : 8,
      children: [
        for (final id in ids)
          Flexible(
            child: ConstrainedBox(
              // Wide machines in a short line would otherwise be tiny.
              constraints: BoxConstraints(maxHeight: height * 0.8, maxWidth: max(height * 0.6, 88)),
              child: Opacity(opacity: faded.contains(id) ? 0.25 : 1, child: ExerciseImage(id)),
            ),
          ),
      ],
    ),
  );
}

/// The switch of the design: a slanted block in a slanted slot.
class SlantSwitch extends StatelessWidget {
  const SlantSwitch(this.value, {super.key});
  final bool value;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget block(Color color, double width, double height, {Widget? child}) => Container(
      width: width,
      height: height,
      padding: const EdgeInsets.all(4),
      decoration: ShapeDecoration(color: color, shape: const SlantBorder(radius: 2)),
      child: child,
    );
    return block(
      value ? c.ink : c.up2,
      56,
      32,
      child: AnimatedAlign(
        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 150),
        alignment: value ? Alignment.centerRight : Alignment.centerLeft,
        child: block(value ? c.bg : c.dim, 24, 24),
      ),
    );
  }
}

/// Words side by side to narrow a list by, the chosen one underlined. Scrolls sideways.
class FilterRow<T> extends StatelessWidget {
  const FilterRow(this.options, this.chosen, this.onChoose, {super.key});
  final Map<T, String> options;
  final T chosen;
  final ValueChanged<T> onChoose;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    child: Row(children: [for (final o in options.entries) _option(context, o)]),
  );

  Widget _option(BuildContext context, MapEntry<T, String> option) {
    final c = context.colors;
    final style = Theme.of(context).textTheme.bodyMedium!;
    final selected = option.key == chosen;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: () => onChoose(option.key),
        child: Container(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          // As wide as its words, so the underline is too.
          child: IntrinsicWidth(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 12),
                Text(
                  option.value,
                  textAlign: TextAlign.center,
                  style: selected ? style.copyWith(fontWeight: FontWeight.w700) : style.copyWith(color: c.dim),
                ),
                const SizedBox(height: 4),
                Container(
                  height: 4,
                  decoration: ShapeDecoration(
                    color: selected ? c.hot : Colors.transparent,
                    shape: const SlantBorder(radius: 0, lean: 0.56),
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
