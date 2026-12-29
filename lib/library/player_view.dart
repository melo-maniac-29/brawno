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
/// The files of [exercise] must already be in [folder] (see ClipStore).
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

  final VoidCallback? onReady;
  final ValueChanged<String>? onError;

  @override
  State<PlayerView> createState() => _PlayerViewState();
}

class _PlayerViewState extends State<PlayerView> {
  MethodChannel? _channel;
  var _paused = false;

  @override
  void didUpdateWidget(PlayerView old) {
    super.didUpdateWidget(old);
    if (old.mistake != widget.mistake) _sendMistake();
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
    final fit = await Isolate.run(() => viewFit(Directory(folder), exercise, female: female, ratio: ratio));
    if (fit != null && mounted && exercise == widget.exercise) {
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
      final paused =
          widget.paused ||
          !onScreen ||
          !TickerMode.valuesOf(context).enabled ||
          !(ModalRoute.isCurrentOf(context) ?? true);
      if (paused != _paused) {
        _paused = paused;
        _send('paused', paused);
      }
      return _view();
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
      _channel = MethodChannel('player/${params.id}')
        ..setMethodCallHandler((call) async {
          if (!mounted) return;
          if (call.method == 'ready') {
            // Before the mistake, which moves the camera itself.
            await _fit();
            if (!mounted) return;
            _sendMistake();
            _send('paused', _paused);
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
