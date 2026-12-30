import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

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
        textStyle: Theme.of(context).textTheme.titleLarge!
            .copyWith(fontStyle: FontStyle.normal, fontWeight: FontWeight.w700, letterSpacing: 0),
        elevation: 0,
      ),
      child: _withIcon(icon, Text(label, textAlign: TextAlign.center)),
    );
  }
}

/// [label] with [icon] before it, when there is one.
Widget _withIcon(IconData? icon, Widget label, {IconData? after}) => icon == null && after == null
    ? label
    : Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          if (icon != null) Icon(icon),
          Flexible(child: label),
          if (after != null) Icon(after),
        ],
      );

/// A slanted button on the page: 40 px to the eye, 48 to the finger.
class SlantButton extends StatelessWidget {
  const SlantButton(
    this.label,
    this.onPressed, {
    super.key,
    this.icon,
    this.trailing,
    this.semanticLabel,
    this.chosen,
    this.small = false,
    this.wide = false,
  });
  final String label;
  final VoidCallback? onPressed;

  /// Drawn before [label], and after it.
  final IconData? icon, trailing;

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
      child: _withIcon(
        icon,
        Text(label, semanticsLabel: semanticLabel, textAlign: TextAlign.center),
        after: trailing,
      ),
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
    this.end = false,
    this.center = false,
    this.icon,
    this.semanticLabel,
  });
  final String label;

  /// Read out instead of [label], where several alike would not tell what each is for.
  final String? semanticLabel;
  final VoidCallback? onPressed;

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
        foregroundColor: c.ink,
        disabledForegroundColor: c.dim,
        textStyle: Theme.of(context).textTheme.labelLarge,
      ),
      child: _withIcon(icon, Text(label, semanticsLabel: semanticLabel, textAlign: center ? TextAlign.center : null)),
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
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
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

/// How often a movement plays before it stands still.
const movementRounds = 3;

/// One exercise: its still picture, or with [moving] its movement over that.
///
/// The movement plays three times and then stands on its first picture; a tap
/// plays it again. When the phone asks for less motion only a tap plays it.
/// Off screen, covered or in a disabled [TickerMode] it waits. The still stays
/// where there is no file for the movement.
class ExerciseImage extends StatelessWidget {
  const ExerciseImage(this.id, {super.key, this.height, this.moving = false, this.large = false});
  final String id;
  final double? height;
  final bool moving;

  /// No longer changes anything: there is one file for each movement. It goes
  /// with the next change to lib/workout, which still passes it.
  final bool large;

  @override
  Widget build(BuildContext context) {
    final still = Image.asset(
      'assets/thumbs/$id.webp',
      height: height,
      fit: BoxFit.contain,
      alignment: Alignment.bottomCenter,
      // One's own exercise without a movement has a mark in the picture's place.
      errorBuilder: (context, _, _) => SizedBox(
        height: height,
        child: Center(
          child: SizedBox(
            key: const ValueKey('no picture'),
            width: 34,
            height: 12,
            child: DecoratedBox(
              decoration: ShapeDecoration(color: context.colors.up2, shape: const SlantBorder()),
            ),
          ),
        ),
      ),
    );
    if (!moving) return still;
    return OnScreen(
      builder: (context, onScreen) => TickerMode(
        enabled: onScreen && (ModalRoute.isCurrentOf(context) ?? true),
        child: _Movement(id, still, key: ValueKey(id)),
      ),
    );
  }
}

/// Plays assets/loops/[id].webp a set number of times. It decodes the file
/// itself, as an [Image] would go on for ever.
class _Movement extends StatefulWidget {
  const _Movement(this.id, this.still, {super.key});
  final String id;
  final Widget still;

  @override
  State<_Movement> createState() => _MovementState();
}

class _MovementState extends State<_Movement> {
  ui.Codec? _codec;
  ui.Image? _image;
  Timer? _next;
  var _left = 0;
  var _on = true;
  var _reading = false, _decoding = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _on = TickerMode.valuesOf(context).enabled;
    if (MediaQuery.disableAnimationsOf(context)) {
      _stop();
    } else if (_codec == null) {
      _read();
    }
    _on ? _step() : _next?.cancel();
  }

  @override
  void dispose() {
    _next?.cancel();
    _image?.dispose();
    _codec?.dispose();
    super.dispose();
  }

  Future<void> _read() async {
    if (_reading) return;
    _reading = true;
    try {
      final data = await DefaultAssetBundle.of(context).load('assets/loops/${widget.id}.webp');
      final codec = await ui.instantiateImageCodec(Uint8List.sublistView(data));
      if (!mounted) return codec.dispose();
      _codec = codec;
      // And once more the first picture, to stand on.
      _left = codec.frameCount * movementRounds + 1;
      _step();
    } on Object {
      // No movement for this exercise: the still stays.
    }
  }

  /// Shows the next picture and waits for as long as it lasts.
  Future<void> _step() async {
    final codec = _codec;
    if (codec == null || !_on || _left == 0 || _decoding || (_next?.isActive ?? false)) return;
    _decoding = true;
    final frame = await codec.getNextFrame();
    _decoding = false;
    if (!mounted) return frame.image.dispose();
    setState(() {
      _image?.dispose();
      _image = frame.image;
    });
    if (--_left > 0 && _on) _next = Timer(frame.duration, _step);
  }

  /// The still again, for a phone that was just asked for less motion.
  void _stop() {
    _next?.cancel();
    _left = 0;
    _image?.dispose();
    _image = null;
  }

  void _again() {
    final codec = _codec;
    if (codec == null) {
      _read();
    } else if (_left == 0) {
      _left = codec.frameCount * movementRounds;
      _step();
    }
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    excludeFromSemantics: true,
    onTap: _again,
    child: Stack(
      // The still alone decides the size, so nothing jumps when the movement starts.
      fit: StackFit.passthrough,
      children: [
        Visibility(
          visible: _image == null,
          maintainSize: true,
          maintainAnimation: true,
          maintainState: true,
          child: widget.still,
        ),
        if (_image != null)
          Positioned.fill(
            key: const ValueKey('loop'),
            child: RawImage(image: _image, fit: BoxFit.contain, alignment: Alignment.bottomCenter),
          ),
      ],
    ),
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
  Animation<double>? _arriving;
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
    // A sheet or page sliding in is still off the screen at the first look, and nothing scrolls.
    _arriving = ModalRoute.of(context)?.animation?..addStatusListener(_arrived);
  }

  void _arrived(AnimationStatus status) {
    if (status == AnimationStatus.completed && _scrolls.isNotEmpty) _check();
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
    _arriving?.removeStatusListener(_arrived);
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
/// Only lib/workout still shows one; it goes with that.
class ExerciseLine extends StatelessWidget {
  const ExerciseLine(
    this.ids, {
    super.key,
    this.height = 168,
    this.padding = const EdgeInsets.symmetric(horizontal: 24),
  });
  final List<String> ids;
  final double height;
  final EdgeInsetsGeometry padding;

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
              child: ExerciseImage(id),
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

/// The name as large as it can be without breaking a word.
class BigName extends StatelessWidget {
  const BigName(this.name, {super.key});
  final String name;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    // Already huge.
    maxScaleFactor: 1.3,
    child: LayoutBuilder(
      builder: (context, size) {
        final wanted = name.length > 9 ? 42.0 : 60.0;
        final style = Theme.of(context).textTheme.displaySmall!
            .copyWith(fontSize: wanted, letterSpacing: wanted * -0.035);
        final scaler = MediaQuery.textScalerOf(context);
        var widest = 0.0;
        for (final word in name.split(' ')) {
          final painter = TextPainter(
            text: TextSpan(text: word, style: style),
            textDirection: TextDirection.ltr,
            textScaler: scaler,
          )..layout();
          widest = max(widest, painter.width);
          painter.dispose();
        }
        // A little room to spare, as the lean reaches past the measured width.
        final fit = min(1.0, (size.maxWidth - 8) / widest);
        return Semantics(
          header: true,
          child: Text(
            name,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: style.copyWith(fontSize: wanted * fit, height: 1.05),
          ),
        );
      },
    ),
  );
}
