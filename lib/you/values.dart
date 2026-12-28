import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:fit_app/ui/format.dart';

const _metresPerMile = 1609.344;

/// The number only, without a unit and without trailing zeros.
String formatDistance(int metres, {required bool miles}) =>
    (metres / (miles ? _metresPerMile : 1000)).toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

/// Metres from what was typed, or null if it is not a distance from 0 to 1000 km.
int? parseDistance(String text, {required bool miles}) {
  final value = text.trim().replaceAll(',', '.');
  if (!RegExp(r'^(\d+\.?\d*|\.\d+)$').hasMatch(value)) return null;
  final metres = double.parse(value) * (miles ? _metresPerMile : 1000);
  return metres <= 1000000 ? metres.round() : null;
}

/// Seconds from "90", "1:30" or "1:02:05", up to a day.
int? parseTime(String text) {
  final value = text.trim();
  if (!RegExp(r'^\d{1,5}$|^(\d{1,2}:)?\d{1,2}:[0-5]\d$').hasMatch(value)) return null;
  final seconds = value.split(':').fold(0, (total, part) => total * 60 + int.parse(part));
  return seconds <= 86400 ? seconds : null;
}

int? parseReps(String text) {
  final value = text.trim();
  if (!RegExp(r'^\d{1,5}$').hasMatch(value)) return null;
  final reps = int.parse(value);
  return reps <= 10000 ? reps : null;
}

/// One set in words, with what its kind of exercise records.
String setText(Kind kind, Values v, {required bool pounds, required bool miles}) {
  final unit = pounds ? 'lb' : 'kg';
  final grams = v.weightGrams;
  final weight = grams == null ? null : '${formatWeight(grams, pounds: pounds)} $unit';
  final reps = v.reps;
  final time = v.durationS == null ? null : formatClock(Duration(seconds: v.durationS!));

  String withReps(String? load) {
    if (load == null) return reps == null ? '' : '$reps ${reps == 1 ? 'rep' : 'reps'}';
    return '$load × ${reps ?? 0}';
  }

  return switch (kind) {
    Kind.weightReps => withReps(weight),
    Kind.bodyweightReps => withReps(null),
    Kind.bodyweightAdded => withReps(weight == null ? null : '+$weight'),
    Kind.bodyweightAssisted => withReps(weight == null ? null : '−$weight'),
    Kind.duration => time ?? '',
    Kind.distanceDuration => [
      if (v.distanceM != null) '${formatDistance(v.distanceM!, miles: miles)} ${miles ? 'mi' : 'km'}',
      ?time,
    ].join(' in '),
  };
}
