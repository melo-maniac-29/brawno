import 'dart:async';

import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// A timer for one set of a warm-up or a stretch. It runs out with a buzz and does nothing else:
/// the set is done when the person says so.
class Countdown extends StatefulWidget {
  const Countdown({super.key, required this.set, required this.seconds, required this.name});
  final int set, seconds;

  /// Which exercise, for a screen reader.
  final String name;

  @override
  State<Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<Countdown> {
  Timer? _tick;
  var _buzzed = false;

  /// Kept with the workout, so scrolling away does not stop it.
  int? get _endsAt => live.countdown?.$1 == widget.set ? live.countdown!.$2 : null;

  @override
  void initState() {
    super.initState();
    if (_endsAt case final end?) {
      _buzzed = end <= live.now();
      _run();
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _run() {
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
      final end = _endsAt;
      if (end == null || end <= live.now()) {
        _tick?.cancel();
        if (end != null && !_buzzed) {
          _buzzed = true;
          HapticFeedback.vibrate();
        }
      }
      if (mounted) setState(() {});
    });
  }

  void _start() {
    live.countdown = (widget.set, live.now() + widget.seconds * 1000);
    _buzzed = false;
    setState(_run);
  }

  void _stop() {
    live.countdown = null;
    _tick?.cancel();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final end = _endsAt;
    if (end == null) {
      return TextAction(
        'Start timer',
        _start,
        icon: Icons.timer_outlined,
        semanticLabel: 'Start timer, ${widget.name}',
      );
    }
    final left = (end - live.now() + 999) ~/ 1000;
    return Wrap(
      spacing: 16,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Semantics(
          liveRegion: left <= 0,
          child: Text(
            left > 0 ? '${formatSeconds(left)} left' : 'Time is up',
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        TextAction(left > 0 ? 'Stop' : 'Again', left > 0 ? _stop : _start),
      ],
    );
  }
}
