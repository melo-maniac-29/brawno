const _gramsPerPound = 453.59237;
const _maxGrams = 1000000;

/// Grams from what was typed, or null if it is not a weight from 0 to 1000 kg.
/// A decimal comma works like a point.
int? parseWeight(String text, {required bool pounds}) {
  final value = text.trim().replaceAll(',', '.');
  if (!RegExp(r'^(\d+\.?\d*|\.\d+)$').hasMatch(value)) return null;
  final grams = double.parse(value) * (pounds ? _gramsPerPound : 1000);
  return grams <= _maxGrams ? grams.round() : null;
}

/// The number only, without a unit and without trailing zeros.
String formatWeight(int grams, {required bool pounds}) =>
    (grams / (pounds ? _gramsPerPound : 1000)).toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

/// 0:52, 1:30 or 1:02:05.
String formatClock(Duration time) {
  final seconds = time.isNegative ? 0 : time.inSeconds;
  String two(int n) => '$n'.padLeft(2, '0');
  final minutes = seconds ~/ 60 % 60;
  final tail = two(seconds % 60);
  return seconds < 3600 ? '$minutes:$tail' : '${seconds ~/ 3600}:${two(minutes)}:$tail';
}
