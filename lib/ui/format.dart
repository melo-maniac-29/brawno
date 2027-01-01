/// How numbers, sets and errors are written, and how typed numbers are read.
library;

import 'package:flutter/foundation.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:flutter/services.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show AnyhowException;

const gramsPerPound = 453.59237;
const metresPerMile = 1609.344;
const _maxGrams = 1000000;

/// Said for what the phone could not do, whatever it had to say about it.
const phoneFailed = 'The phone could not do that. Try again.';

/// An error that says in [sentence] what happened, ready to be shown.
abstract interface class Plain implements Exception {
  String get sentence;
}

/// The core writes its errors in plain words; only the first line of one is for people.
String errorText(Object error) => switch (error) {
  AnyhowException() => error.message.split('\n').first,
  StateError() => error.message,
  String() => error,
  Plain() => error.sentence,
  // The codes our Android code gives, with words written for people.
  PlatformException(code: 'phone' || 'google', :final message?) => message,
  PlatformException() || MissingPluginException() => phoneFailed,
  // Nothing a machine wrote is for a person to read; it goes to the log.
  _ => _unknown(error),
};

String _unknown(Object error) {
  debugPrint('$error');
  return 'Something went wrong. Try again.';
}

String plural(int count, String word) => '$count $word${count == 1 ? '' : 's'}';

String capitalised(String text) => text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

final _decimal = RegExp(r'^(\d+\.?\d*|\.\d+)$');

/// A typed number that is not negative, or null. A decimal comma works like a point.
double? _number(String text) {
  final value = text.trim().replaceAll(',', '.');
  return _decimal.hasMatch(value) ? double.parse(value) : null;
}

/// Without trailing zeros.
String _trimmed(double value) => value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

/// Grams from what was typed, or null if it is not a weight from 0 to 1000 kg.
int? parseWeight(String text, {required bool pounds}) {
  final value = _number(text);
  if (value == null) return null;
  final grams = value * (pounds ? gramsPerPound : 1000);
  return grams <= _maxGrams ? grams.round() : null;
}

/// The number only, without a unit. What was typed comes back as typed; a weight that is round in the
/// other unit, or was worked out, is written with one decimal: 77.5 kg is "170.9" lb.
String formatWeight(int grams, {required bool pounds}) {
  final unit = pounds ? gramsPerPound : 1000.0;
  final value = grams / unit;
  bool exact(double shown) => (shown * unit).round() == grams;
  // Plates go down to an eighth.
  final eighths = (value * 8).round() / 8;
  if (exact(eighths)) return '$eighths'.replaceFirst(RegExp(r'\.0$'), '');
  // Stored from the other unit: whole kilos end in 50 g or 00 g, pounds are halves.
  const halfPound = gramsPerPound / 2;
  final other = pounds ? grams % 50 == 0 : ((grams / halfPound).round() * halfPound).round() == grams;
  if (!other && exact(double.parse(value.toStringAsFixed(2)))) return _trimmed(value);
  return value.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
}

/// Metres from what was typed, or null if it is not a distance from 0 to 1000 km.
/// With [short] the number is in metres, otherwise in kilometres or miles.
int? parseDistance(String text, {required bool miles, bool short = false}) {
  final value = _number(text);
  if (value == null) return null;
  final metres = value * (short ? 1 : (miles ? metresPerMile : 1000));
  return metres <= 1000000 ? metres.round() : null;
}

/// The number only, without a unit.
String formatDistance(int metres, {required bool miles, bool short = false}) =>
    _trimmed(metres / (short ? 1 : (miles ? metresPerMile : 1000)));

/// Whole reps from 0 to 9999, or null.
int? parseReps(String text) {
  final value = text.trim();
  if (!RegExp(r'^\d{1,4}$').hasMatch(value)) return null;
  return int.parse(value);
}

/// Seconds from "90", "1:30" or "1:02:05", up to a day, or null.
int? parseTime(String text) {
  final value = text.trim();
  if (!RegExp(r'^(\d{1,5}|\d{1,4}:[0-5]\d|\d{1,2}:[0-5]\d:[0-5]\d)$').hasMatch(value)) return null;
  final seconds = value.split(':').fold(0, (total, part) => total * 60 + int.parse(part));
  return seconds <= 86400 ? seconds : null;
}

/// 0:52, 1:30 or 1:02:05.
String formatClock(Duration time) {
  final seconds = time.isNegative ? 0 : time.inSeconds;
  String two(int n) => '$n'.padLeft(2, '0');
  final minutes = seconds ~/ 60 % 60;
  final tail = two(seconds % 60);
  return seconds < 3600 ? '$minutes:$tail' : '${seconds ~/ 3600}:${two(minutes)}:$tail';
}

String formatSeconds(int seconds) => formatClock(Duration(seconds: seconds));

String restText(int seconds) => seconds == 0 ? 'Off' : formatSeconds(seconds);

String weightUnit({required bool pounds}) => pounds ? 'lb' : 'kg';

String distanceUnit({required bool miles, bool short = false}) => short ? 'm' : (miles ? 'mi' : 'km');

/// What is logged of a set.
enum Field { weight, reps, duration, distance }

/// Whether weight is carried along a distance or held for a time. Known by name only.
bool isLoadedCarry(Exercise e) =>
    (e.kind == Kind.duration || e.kind == Kind.distanceDuration) &&
    RegExp('carry|carries|sled|pinch|with load', caseSensitive: false).hasMatch(e.name);

/// What is logged for an exercise, in the order shown.
List<Field> fieldsFor(Exercise e) => [
  if (isLoadedCarry(e)) Field.weight,
  ...switch (e.kind) {
    Kind.weightReps || Kind.bodyweightAdded || Kind.bodyweightAssisted => const [Field.weight, Field.reps],
    Kind.bodyweightReps => const [Field.reps],
    Kind.duration => const [Field.duration],
    Kind.distanceDuration => const [Field.distance, Field.duration],
  },
];

/// Pull ups with nothing hung on have no weight to say: never "+0 kg".
bool noWeightAdded(Kind kind, int? grams) => kind == Kind.bodyweightAdded && (grams ?? 0) == 0;

/// One set in words: "22.5 kg × 10", "12 reps", "5 km in 25:00".
///
/// With [units] false it is the short form of a table, where the column already
/// says the unit of weight: "22.5 × 10". [carry] writes distances in metres.
/// Empty when there is nothing to say.
String setText(
  Kind kind,
  Values v, {
  required bool pounds,
  required bool miles,
  bool units = true,
  bool carry = false,
}) {
  final sign = switch (kind) {
    Kind.bodyweightAdded => '+',
    Kind.bodyweightAssisted => '−',
    _ => '',
  };
  final grams = v.weightGrams;
  final weight = grams == null || kind == Kind.bodyweightReps || noWeightAdded(kind, grams)
      ? null
      : '$sign${formatWeight(grams, pounds: pounds)}${units ? ' ${weightUnit(pounds: pounds)}' : ''}';
  final timed = kind == Kind.duration || kind == Kind.distanceDuration;
  if (!timed) {
    final reps = v.reps;
    if (reps == null) return weight ?? '';
    return weight == null ? plural(reps, 'time') : '$weight × $reps';
  }
  final metres = v.distanceM;
  final logged = [
    if (metres != null && kind == Kind.distanceDuration)
      '${formatDistance(metres, miles: miles, short: carry)} ${distanceUnit(miles: miles, short: carry)}',
    if (v.durationS != null) formatSeconds(v.durationS!),
  ].join(units ? ' in ' : ', ');
  return [?weight, if (logged.isNotEmpty) logged].join(', ');
}

/// Past sets as everywhere: the weight once, then the reps, "47.5 kg: 10, 10, 9", and a new weight on a
/// new line. Warm-up sets come apart, to be written last and paler. "lighter set" and "all you can"
/// stand after their number.
({String work, String warmUp}) setsText(
  List<(Values, SetType)> sets,
  Kind kind, {
  required bool pounds,
  required bool miles,
  bool carry = false,
}) {
  final timed = kind == Kind.duration || kind == Kind.distanceDuration;
  String? weight(Values v) {
    final grams = v.weightGrams;
    if (grams == null || kind == Kind.bodyweightReps || noWeightAdded(kind, grams)) return null;
    final sign = kind == Kind.bodyweightAdded ? '+' : '';
    final help = kind == Kind.bodyweightAssisted ? ' help' : '';
    return '$sign${formatWeight(grams, pounds: pounds)} ${weightUnit(pounds: pounds)}$help';
  }

  List<String> lines(Iterable<(Values, SetType)> of) {
    // Sets that follow one another at one weight share a line.
    final groups = <(String?, List<(Values, SetType)>)>[];
    final apart = <String>[];
    String marked(String text, SetType type) => switch (type) {
      SetType.drop => '$text, lighter set',
      SetType.failure => '$text, all you can',
      SetType.normal || SetType.warmUp => text,
    };
    for (final (v, type) in of) {
      if (timed || v.reps == null) {
        final text = setText(kind, v, pounds: pounds, miles: miles, carry: carry);
        if (text.isNotEmpty) apart.add(marked(text, type));
        continue;
      }
      final at = weight(v);
      if (groups.isEmpty || groups.last.$1 != at) groups.add((at, []));
      groups.last.$2.add((v, type));
    }
    return [
      for (final (at, sets) in groups)
        () {
          final reps = [for (final (v, type) in sets) marked('${v.reps}', type)].join(', ');
          if (at != null) return '$at: $reps';
          if (sets.any((s) => s.$2 == SetType.drop || s.$2 == SetType.failure)) return 'Times: $reps';
          return sets.length == 1 ? plural(sets.single.$1.reps!, 'time') : '$reps times';
        }(),
      if (apart.isNotEmpty) apart.join(', '),
    ];
  }

  return (
    work: lines(sets.where((s) => s.$2 != SetType.warmUp)).join('\n'),
    warmUp: lines(sets.where((s) => s.$2 == SetType.warmUp)).map((line) => 'Warm-up $line').join('\n'),
  );
}
