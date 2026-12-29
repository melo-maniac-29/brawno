import 'package:fit_app/app.dart';
import 'package:fit_app/library/player_view.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// Whether there is 3D for this movement.
bool hasClip(String? clipId) => clipId != null && (clips.manifest['clips'] as Map).containsKey(clipId);

/// The 3D player of one movement, with its still picture until that is ready.
///
/// When [interactive] it can be turned by hand, and says when it is downloading
/// or could not. Otherwise it is decoration: the still simply stays, also when
/// the phone asks for less motion.
class ModelView extends StatefulWidget {
  const ModelView(this.clipId, {super.key, this.mistake, this.interactive = false, this.paused = false});
  final String clipId;
  final String? mistake;
  final bool interactive;
  final bool paused;

  @override
  State<ModelView> createState() => _ModelViewState();
}

class _ModelViewState extends State<ModelView> {
  (String, bool)? _wanted;
  var _downloaded = false;
  var _ready = false;
  String? _failed;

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

  bool get _still => !widget.interactive && MediaQuery.disableAnimationsOf(context);

  void _want() {
    if (_still) return;
    final wanted = (widget.clipId, settings.value.femaleBody);
    // Coming back to a page is another chance after a failure without status.
    final again = !widget.interactive && _failed != null && TickerMode.valuesOf(context).enabled;
    if (wanted == _wanted && !again) return;
    _wanted = wanted;
    _fetch();
  }

  Future<void> _fetch() async {
    final wanted = _wanted!;
    _downloaded = _ready = false;
    _failed = null;
    try {
      await clips.ensure(wanted.$1, female: wanted.$2);
      if (mounted && wanted == _wanted) setState(() => _downloaded = true);
    } on Object {
      if (mounted && wanted == _wanted) {
        setState(() => _failed = 'The 3D could not be downloaded. Check your connection and try again.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final playing = _downloaded && _failed == null && !_still;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (playing)
          PlayerView(
            folder: clips.folder.path,
            exercise: _wanted!.$1,
            dark: Theme.of(context).brightness == Brightness.dark,
            female: _wanted!.$2,
            mistake: widget.mistake,
            interactive: widget.interactive,
            paused: widget.paused || MediaQuery.disableAnimationsOf(context),
            onReady: () => setState(() => _ready = true),
            onError: (_) => setState(() => _failed = 'The 3D could not be shown on this phone.'),
          ),
        if (!playing || !_ready) IgnorePointer(child: ExerciseImage(widget.clipId, moving: !widget.paused)),
        // The figure fades into the page. Under the status, which must stay clear.
        if (widget.interactive) const Positioned(left: 0, right: 0, bottom: 0, height: 56, child: _Fade()),
        if (widget.interactive && (_failed != null || !_downloaded))
          Align(alignment: Alignment.bottomCenter, child: _status(context)),
      ],
    );
  }

  Widget _status(BuildContext context) {
    final c = context.colors;
    return Container(
      color: c.bg.withValues(alpha: 0.92),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
      width: double.infinity,
      child: SingleChildScrollView(
        child: Semantics(
          liveRegion: true,
          child: _failed != null
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_failed!, textAlign: TextAlign.center),
                    TextAction(
                      'Try again',
                      () => setState(() {
                        _fetch();
                      }),
                    ),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Downloading 3D', style: TextStyle(color: c.dim)),
                    const SizedBox(height: 8),
                    // With less motion asked for, the words are enough.
                    if (!MediaQuery.disableAnimationsOf(context)) const LinearProgressIndicator(),
                  ],
                ),
        ),
      ),
    );
  }
}

class _Fade extends StatelessWidget {
  const _Fade();

  @override
  Widget build(BuildContext context) {
    final bg = context.colors.bg;
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [bg.withValues(alpha: 0), bg],
          ),
        ),
      ),
    );
  }
}
