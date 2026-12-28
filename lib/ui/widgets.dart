import 'package:fit_app/ui/shapes.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

/// The name of a tab, at the top left.
class PageTitle extends StatelessWidget {
  const PageTitle(this.title, {super.key});
  final String title;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topLeft,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
      child: Text(title, style: Theme.of(context).textTheme.headlineSmall),
    ),
  );
}

/// The one big action on a screen.
class MainButton extends StatelessWidget {
  const MainButton(this.label, this.onPressed, {super.key});
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        minimumSize: const Size(double.infinity, 60),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
        shape: const SlantBorder(),
        backgroundColor: c.ink,
        foregroundColor: c.bg,
        disabledBackgroundColor: c.up2,
        disabledForegroundColor: c.dim,
        textStyle: Theme.of(context).textTheme.titleLarge,
        elevation: 0,
      ),
      child: Text(label, textAlign: TextAlign.center),
    );
  }
}

/// A smaller control beside the main one: steppers, rest time, swaps.
class SideButton extends StatelessWidget {
  const SideButton(this.label, this.onPressed, {super.key, this.semanticLabel});
  final String label;
  final VoidCallback? onPressed;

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
      child: Text(label, semanticsLabel: semanticLabel, textAlign: TextAlign.center),
    );
  }
}

/// A secondary action written as plain text.
class TextAction extends StatelessWidget {
  const TextAction(this.label, this.onPressed, {super.key, this.danger = false});
  final String label;
  final VoidCallback? onPressed;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: EdgeInsets.zero,
        shape: const RoundedRectangleBorder(),
        foregroundColor: danger ? c.hotText : c.ink,
        disabledForegroundColor: c.dim,
        textStyle: Theme.of(context).textTheme.labelLarge,
      ),
      child: Text(label),
    );
  }
}

/// One exercise: the still picture at once, with its moving loop over it.
///
/// The loop is paused while off screen, covered, or in a disabled [TickerMode].
/// The still stays when [moving] is false, the phone asks for less motion, or
/// there is no loop file.
class ExerciseImage extends StatefulWidget {
  const ExerciseImage(this.id, {super.key, this.height, this.moving = true});
  final String id;
  final double? height;
  final bool moving;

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
        child: Image.asset(
          'assets/loops/${widget.id}.webp',
          fit: BoxFit.contain,
          alignment: Alignment.bottomCenter,
          excludeFromSemantics: true,
          gaplessPlayback: true,
          frameBuilder: (_, loop, frame, _) => layers(loop, playing: frame != null),
          errorBuilder: (_, _, _) => layers(null, playing: false),
        ),
      ),
    );
  }
}

/// Tells [builder] whether any of this widget is on the screen. Scrolling pages
/// that are not lazy keep their off-screen children alive, so those must be told.
class OnScreen extends StatefulWidget {
  const OnScreen({super.key, required this.builder});
  final Widget Function(BuildContext context, bool onScreen) builder;

  @override
  State<OnScreen> createState() => _OnScreenState();
}

class _OnScreenState extends State<OnScreen> {
  final _scrolls = <ScrollableState>[];
  var _onScreen = true;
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

/// Several exercises standing on one line. Figures shrink when there are many.
class ExerciseLine extends StatelessWidget {
  const ExerciseLine(this.ids, {super.key, this.height = 150});
  final List<String> ids;
  final double height;

  @override
  Widget build(BuildContext context) => Container(
    height: height,
    padding: const EdgeInsets.symmetric(horizontal: 20),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final id in ids)
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: height * 0.76),
              child: ExerciseImage(id),
            ),
          ),
      ],
    ),
  );
}

/// The look of the text fields in the design.
InputDecoration fieldDecoration(BuildContext context, {String? hint, String? suffix}) {
  final c = context.colors;
  OutlineInputBorder border(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: color),
  );
  return InputDecoration(
    hintText: hint,
    hintStyle: TextStyle(color: c.dim),
    suffixText: suffix,
    suffixStyle: TextStyle(color: c.dim),
    filled: true,
    fillColor: c.up,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 15),
    constraints: const BoxConstraints(minHeight: 52),
    enabledBorder: border(c.line),
    focusedBorder: border(c.ink),
  );
}
