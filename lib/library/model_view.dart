import 'package:fit_app/app.dart';
import 'package:fit_app/library/player_view.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// Whether there is 3D for this movement.
bool hasClip(String? clipId) => clipId != null && (clips.manifest['clips'] as Map).containsKey(clipId);

/// The 3D player of one movement. Until it is ready there is the moving picture,
/// or the still where there is none.
///
/// It can be turned by hand, and says under the picture when it is loading or could not. It
/// paints its own background, so it needs one plain colour behind it: that of
/// the page, or [background].
class ModelView extends StatefulWidget {
  const ModelView(this.clipId, {super.key, this.mistake, this.paused = false, this.background, this.onTurnable});
  final String clipId;
  final String? mistake;
  final bool paused;

  /// The colour behind the figure when it is not the page's.
  final Color? background;

  /// Told whether there is a figure that can be turned by hand: not while it loads, and not when it
  /// could not be loaded or shown.
  final ValueChanged<bool>? onTurnable;

  @override
  State<ModelView> createState() => _ModelViewState();
}

class _ModelViewState extends State<ModelView> {
  (String, bool)? _wanted;
  var _downloaded = false;
  var _ready = false;

  /// The files did not arrive, or the phone could not show them.
  var _offline = false, _broken = false;

  /// Whether there is a moving picture to watch meanwhile.
  var _moves = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _want();
  }

  @override
  void didUpdateWidget(ModelView old) {
    super.didUpdateWidget(old);
    _want();
  }

  void _want() {
    final wanted = (widget.clipId, settings.value.femaleBody);
    if (wanted == _wanted) return;
    _wanted = wanted;
    _fetch();
  }

  /// After the frame, as this may be asked while the page above is being built.
  void _tell() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) widget.onTurnable?.call(_ready && !_broken);
  });

  Future<void> _fetch() async {
    final wanted = _wanted!;
    _downloaded = _ready = _offline = _broken = false;
    _tell();
    final bundle = DefaultAssetBundle.of(context);
    try {
      await clips.ensure(wanted.$1, female: wanted.$2);
      if (mounted && wanted == _wanted) setState(() => _downloaded = true);
    } on Object {
      var moves = true;
      try {
        await bundle.load('assets/loops/${wanted.$1}.webp');
      } on Object {
        moves = false;
      }
      if (mounted && wanted == _wanted) {
        setState(() {
          _offline = true;
          _moves = moves;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final playing = _downloaded && !_broken;
    return LayoutBuilder(
      builder: (context, room) => Column(
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (playing)
                  PlayerView(
                    folder: clips.folder.path,
                    exercise: _wanted!.$1,
                    dark: Theme.of(context).brightness == Brightness.dark,
                    female: _wanted!.$2,
                    mistake: widget.mistake,
                    background: widget.background,
                    paused: widget.paused,
                    onlyOnTap: MediaQuery.disableAnimationsOf(context),
                    onReady: () {
                      setState(() => _ready = true);
                      _tell();
                    },
                    onError: (_) {
                      setState(() => _broken = true);
                      _tell();
                    },
                  ),
                if (!playing || !_ready)
                  IgnorePointer(
                    // Over the player, taps and drags are for the player.
                    ignoring: playing,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: TickerMode(enabled: !widget.paused, child: ExerciseImage(widget.clipId, moving: true)),
                    ),
                  ),
                // The figure fades into the page. A mistake is shown close up, which cuts the
                // figure at the top too: the head must not end in a hard line.
                if (widget.background == null || widget.mistake != null)
                  Positioned(left: 0, right: 0, bottom: 0, height: 56, child: _Fade(widget.background)),
                if (widget.mistake != null)
                  Positioned(left: 0, right: 0, top: 0, height: 56, child: _Fade(widget.background, top: true)),
                // Over the picture, so nothing moves when it goes.
                if (!_offline && !_broken && !_downloaded)
                  Positioned(left: 0, right: 0, bottom: 0, child: _status(context)),
              ],
            ),
          ),
          if (_offline || _broken)
            ConstrainedBox(
              // With large words they scroll, and some of the picture stays.
              constraints: BoxConstraints(maxHeight: room.maxHeight * 0.6),
              child: _status(context),
            ),
        ],
      ),
    );
  }

  Widget _status(BuildContext context) {
    final c = context.colors;
    return Container(
      color: widget.background ?? c.bg,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
      width: double.infinity,
      child: SingleChildScrollView(
        child: Semantics(
          liveRegion: true,
          child: _offline || _broken
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _failure(context),
                    TextAction(
                      'Try again',
                      () => setState(() {
                        _fetch();
                      }),
                    ),
                  ],
                )
              : ValueListenableBuilder(valueListenable: clips.received, builder: _progress),
        ),
      ),
    );
  }

  Widget _failure(BuildContext context) {
    if (_broken) return const Text('This phone cannot show the 3D picture.', textAlign: TextAlign.center);
    if (_moves && !MediaQuery.disableAnimationsOf(context)) {
      return const Text('To turn the figure by hand, connect to the internet once.', textAlign: TextAlign.center);
    }
    return const Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: 'You need internet the first time.',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          TextSpan(text: ' After that it stays on your phone.'),
        ],
      ),
      textAlign: TextAlign.center,
    );
  }

  Widget _progress(BuildContext context, int _, Widget? _) {
    final (:got, :total) = clips.progress(_wanted!.$1, female: _wanted!.$2);
    String megabytes(int bytes) => (bytes / 1000000).toStringAsFixed(1);
    // The files are only counted once the download has looked at them.
    final counted = total > 0 && got > 0;
    return Text(
      counted ? 'Loading, ${megabytes(got)} of ${megabytes(total)} MB' : 'Loading the movement',
      textAlign: TextAlign.center,
      style: TextStyle(color: context.colors.dim),
    );
  }
}

class _Fade extends StatelessWidget {
  const _Fade(this.color, {this.top = false});

  /// What it fades into; the page's colour when null.
  final Color? color;
  final bool top;

  @override
  Widget build(BuildContext context) {
    final bg = color ?? context.colors.bg;
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: top ? Alignment.bottomCenter : Alignment.topCenter,
            end: top ? Alignment.topCenter : Alignment.bottomCenter,
            colors: [bg.withValues(alpha: 0), bg],
          ),
        ),
      ),
    );
  }
}
