/// The standing figure with muscles painted red: a grey picture and a layer for each muscle over it.
/// tool/bodies makes them.
library;

import 'dart:math';

import 'package:material_ui/material_ui.dart';

/// The muscles that have a layer, by the name of their file.
const _layered = {
  'abductors', 'adductors', 'biceps', 'calves', 'chest', 'core', 'forearms', 'front-delts', 'glutes', //
  'hamstrings', 'hip-flexors', 'lats', 'lower-back', 'neck', 'obliques', 'quads', 'rear-delts', 'side-delts',
  'tibialis', 'traps', 'triceps', 'upper-back',
};

/// Those that show from the front.
const _front = {
  'abductors', 'adductors', 'biceps', 'chest', 'core', 'forearms', 'front-delts', 'hip-flexors', 'neck', //
  'obliques', 'quads', 'side-delts', 'tibialis',
};

/// How red each muscle is, from its sets: the most trained is full red.
Map<String, double> redness(Map<String, int> sets) {
  final most = sets.values.fold(0, max);
  return {
    for (final MapEntry(key: muscle, value: n) in sets.entries)
      // A single set can still be seen.
      if (n > 0 && _layered.contains(_file(muscle))) _file(muscle): 0.35 + 0.65 * n / most,
  };
}

String _file(String muscle) => muscle.toLowerCase().replaceAll(' ', '-');

/// Whether the back of the figure shows more red than the front.
bool backFirst(Map<String, double> red) {
  double of(bool front) => red.entries.where((e) => _front.contains(e.key) == front).fold(0, (sum, e) => sum + e.value);
  return of(false) > of(true);
}

/// The pictures one view is made of.
List<(AssetImage, double)> _layers(Map<String, double> red, {required bool female, required bool back}) {
  final start = 'assets/body/${female ? 'female' : 'male'}-${back ? 'back' : 'front'}';
  return [
    (AssetImage('$start-base.webp'), 1),
    for (final MapEntry(key: muscle, value: share) in red.entries) (AssetImage('$start-$muscle.webp'), share),
  ];
}

/// Loads the pictures, so that a picture taken right after shows them.
Future<void> loadBodies(BuildContext context, Map<String, double> red, {required bool female}) => Future.wait([
  for (final back in [false, true])
    for (final (image, _) in _layers(red, female: female, back: back)) precacheImage(image, context),
]);

/// One view, [height] high.
class PaintedBody extends StatelessWidget {
  const PaintedBody(this.red, {super.key, required this.female, required this.back, required this.height});
  final Map<String, double> red;
  final bool female, back;
  final double height;

  /// Width to height of the pictures.
  static const ratio = 420 / 860;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      height: height,
      width: height * ratio,
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (final (image, share) in _layers(red, female: female, back: back))
            Image(
              image: image,
              opacity: AlwaysStoppedAnimation(share),
              filterQuality: FilterQuality.medium,
              gaplessPlayback: true,
            ),
        ],
      ),
    ),
  );
}
