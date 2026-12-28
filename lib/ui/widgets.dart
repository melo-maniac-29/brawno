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
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Text(title, style: Theme.of(context).textTheme.titleMedium),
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
        minimumSize: const Size(double.infinity, 64),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        backgroundColor: c.ink,
        foregroundColor: c.bg,
        disabledBackgroundColor: c.line,
        disabledForegroundColor: c.dim,
        textStyle: Theme.of(context).textTheme.titleMedium!.copyWith(fontSize: 20, fontWeight: FontWeight.w700),
        elevation: 0,
      ),
      child: Text(label, textAlign: TextAlign.center),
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
  ScrollPosition? _scroll;
  var _onScreen = true;
  var _checking = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context)?.position;
    if (position == _scroll) return;
    _scroll?.removeListener(_check);
    _scroll = position?..addListener(_check);
  }

  @override
  void dispose() {
    _scroll?.removeListener(_check);
    super.dispose();
  }

  /// A scrolling page that is not lazy keeps off-screen children alive, so
  /// look where this one is after the frame is laid out.
  void _check() {
    if (_checking) return;
    _checking = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checking = false;
      if (!mounted) return;
      final box = context.findRenderObject() as RenderBox;
      final onScreen = (box.localToGlobal(Offset.zero) & box.size).overlaps(Offset.zero & MediaQuery.sizeOf(context));
      if (onScreen != _onScreen) setState(() => _onScreen = onScreen);
    });
  }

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
    if (_scroll != null) _check();

    Widget layers(Widget? loop, {required bool playing}) => Stack(
      // The still alone decides the size, so nothing jumps when the loop starts.
      fit: StackFit.passthrough,
      children: [
        Visibility(visible: !playing, maintainSize: true, maintainAnimation: true, maintainState: true, child: still),
        if (loop != null) Positioned.fill(key: const ValueKey('loop'), child: loop),
      ],
    );

    return TickerMode(
      // Image stops asking for frames while tickers are off.
      enabled: _onScreen && (ModalRoute.isCurrentOf(context) ?? true),
      child: Image.asset(
        'assets/loops/${widget.id}.webp',
        fit: BoxFit.contain,
        alignment: Alignment.bottomCenter,
        excludeFromSemantics: true,
        gaplessPlayback: true,
        frameBuilder: (_, loop, frame, _) => layers(loop, playing: frame != null),
        errorBuilder: (_, _, _) => layers(null, playing: false),
      ),
    );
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
    padding: const EdgeInsets.symmetric(horizontal: 14),
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: context.colors.line)),
    ),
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
