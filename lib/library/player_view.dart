import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:fit_app/library/view_fit.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The Android 3D player. It draws on its own surface, so it needs hybrid composition.
///
/// The files of [exercise] must already be in [folder] (see ClipStore). The
/// movement plays three times and then stands still; a tap plays it again.
class PlayerView extends StatefulWidget {
  const PlayerView({
    super.key,
    required this.folder,
    required this.exercise,
    required this.dark,
    required this.female,
    this.mistake,
    this.background,
    this.paused = false,
    this.onlyOnTap = false,
    this.onReady,
    this.onError,
  });

  final String folder;
  final String exercise;
  final bool dark;
  final bool female;

  /// Id of the mistake to show, or null for good form.
  final String? mistake;

  /// Painted behind the figure; the page's colour when null.
  final Color? background;

  /// Freezes the movement. It also freezes by itself while scrolled off screen,
  /// while tickers are off, and while another route or sheet covers this one.
  final bool paused;

  /// The movement waits for a tap, for a phone asked to move less.
  final bool onlyOnTap;

  final VoidCallback? onReady;
  final ValueChanged<String>? onError;

  @override
  State<PlayerView> createState() => _PlayerViewState();
}

class _PlayerViewState extends State<PlayerView> {
  MethodChannel? _channel;
  var _paused = false;

  /// Freezes it from outside: hidden, covered or asked to.
  var _held = false;

  /// The player only plays or stands, so the rounds are counted here, a picture at a time.
  late var _asked = !widget.onlyOnTap;
  ({Duration round, int fps})? _length;
  var _played = 0;
  Timer? _count;
  Offset? _down;

  bool get _done {
    final length = _length;
    if (!_asked) return true;
    return length != null && _played >= length.round.inMicroseconds * length.fps ~/ 1000000 * movementRounds;
  }

  @override
  void didUpdateWidget(PlayerView old) {
    super.didUpdateWidget(old);
    if (old.onlyOnTap != widget.onlyOnTap) {
      _asked = !widget.onlyOnTap;
      _played = 0;
    }
    if (old.mistake != widget.mistake) {
      _sendMistake();
      if (!widget.onlyOnTap) _again();
    }
  }

  @override
  void dispose() {
    _count?.cancel();
    super.dispose();
  }

  /// Plays it again from the first picture. While it is moving there is nothing to do.
  void _again() {
    if (!_done) return;
    setState(() {
      _asked = true;
      _played = 0;
    });
  }

  /// Counts while it moves, and tells the player when to stand.
  void _sync() {
    final length = _length;
    if (_held || _done || length == null) {
      _count?.cancel();
      _count = null;
    } else {
      _count ??= Timer.periodic(Duration(microseconds: 1000000 ~/ length.fps), (_) {
        _played++;
        if (_done) setState(() {});
      });
    }
    final paused = _held || _done;
    if (paused != _paused) {
      _paused = paused;
      _send('paused', paused);
    }
  }

  void _sendMistake() => _send('mistake', widget.mistake);

  Future<void> _send(String method, Object? argument) async {
    // Ignored if the native view is not there yet; it is sent again when ready.
    await _channel?.invokeMethod<void>(method, argument).catchError((_) {}, test: (e) => e is MissingPluginException);
  }

  /// Moves the camera back if the machine does not fit the way the files frame it,
  /// and tells the player how much to keep in the picture while it turns.
  Future<void> _fit() async {
    final size = context.size;
    if (size == null || size.isEmpty) return;
    final folder = widget.folder, exercise = widget.exercise, female = widget.female;
    final ratio = size.height / size.width;
    // Megabytes to read and measure: not where the screen is drawn.
    final (fit, length) = await Isolate.run(
      () => (
        viewFit(Directory(folder), exercise, female: female, ratio: ratio),
        movementLength(Directory(folder), exercise),
      ),
    );
    if (!mounted || exercise != widget.exercise) return;
    _length = length;
    if (fit != null) {
      final camera = fit.camera;
      await _send('fit', {
        'box': fit.box,
        if (camera != null) ...{'x': camera.x, 'y': camera.y, 'z': camera.z, 'zoom': camera.zoom},
      });
    }
  }

  @override
  Widget build(BuildContext context) => OnScreen(
    builder: (context, onScreen) {
      _held =
          widget.paused ||
          !onScreen ||
          !TickerMode.valuesOf(context).enabled ||
          !(ModalRoute.isCurrentOf(context) ?? true);
      _sync();
      // A tap, not a drag: the drag turns the figure, and the native view has it too.
      return Listener(
        onPointerDown: (event) => _down = event.position,
        onPointerUp: (event) {
          if (_down case final down? when (event.position - down).distance < kTouchSlop) _again();
        },
        child: _view(),
      );
    },
  );

  Widget _view() => PlatformViewLink(
    // A new native view whenever one of these changes.
    key: ValueKey((widget.folder, widget.exercise, widget.dark, widget.female, widget.background)),
    viewType: 'player',
    surfaceFactory: (context, controller) => AndroidViewSurface(
      controller: controller as AndroidViewController,
      hitTestBehavior: PlatformViewHitTestBehavior.opaque,
      gestureRecognizers: {Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new)},
    ),
    onCreatePlatformView: (params) {
      // A new player starts from the first picture.
      _count?.cancel();
      _count = null;
      _length = null;
      _played = 0;
      _asked = !widget.onlyOnTap;
      _channel = MethodChannel('player/${params.id}')
        ..setMethodCallHandler((call) async {
          if (!mounted) return;
          if (call.method == 'ready') {
            // Before the mistake, which moves the camera itself.
            await _fit();
            if (!mounted) return;
            _sendMistake();
            _send('paused', _paused);
            // The length is known now: the next build starts to count.
            setState(() {});
            widget.onReady?.call();
          } else if (call.method == 'error') {
            widget.onError?.call('${call.arguments}');
          }
        });
      return PlatformViewsService.initExpensiveAndroidView(
          id: params.id,
          viewType: 'player',
          layoutDirection: TextDirection.ltr,
          creationParams: {
            'folder': widget.folder,
            'exercise': widget.exercise,
            'mistake': widget.mistake,
            'dark': widget.dark,
            'female': widget.female,
            'paused': _paused,
            'background': (widget.background ?? (widget.dark ? AppColors.dark : AppColors.light).bg).toARGB32(),
          },
          creationParamsCodec: const StandardMessageCodec(),
        )
        ..addOnPlatformViewCreatedListener(params.onPlatformViewCreated)
        ..create();
    },
  );
}
