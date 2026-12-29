/// Timers a test rings by hand, so that it neither waits for a clock nor races one.
library;

import 'dart:async';

/// Runs code whose timers of [from] or longer are held back. Shorter ones run as always.
class HeldTimers {
  HeldTimers({required this.from});
  final Duration from;
  final _held = <HeldTimer>[];

  /// The one that is set. There must be exactly one.
  HeldTimer get single => _held.where((t) => t.isActive).single;

  T run<T>(T Function() body) => runZoned(
    body,
    zoneSpecification: ZoneSpecification(
      createTimer: (_, parent, zone, duration, ring) {
        if (duration < from) return parent.createTimer(zone, duration, ring);
        final timer = HeldTimer._(duration, ring);
        _held.add(timer);
        return timer;
      },
    ),
  );
}

class HeldTimer implements Timer {
  HeldTimer._(this.duration, this._ring);
  final Duration duration;
  final void Function() _ring;

  @override
  bool isActive = true;
  @override
  int get tick => isActive ? 0 : 1;
  @override
  void cancel() => isActive = false;

  /// What its time being over does.
  void ring() {
    isActive = false;
    _ring();
  }
}
