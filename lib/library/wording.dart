/// How exercises, sets and days are written, and how typed numbers are read.
library;

import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:fit_app/ui/format.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show AnyhowException;

const _metresPerMile = 1609.344;

/// The core writes its errors in plain words.
String errorText(Object error) => switch (error) {
  AnyhowException() => error.message.split('\n\n').first,
  StateError() => error.message,
  _ => 'Something went wrong. $error',
};

/// The picture and 3D of an exercise: its own, or the movement it borrows.
String pictureId(Exercise e) => e.clipId ?? e.id;

String mainMuscle(Exercise e) => e.muscles.isEmpty ? '' : e.muscles.reduce((a, b) => b.share > a.share ? b : a).name;

/// "Chest, front delts, triceps"
String muscleText(List<MuscleShare> muscles) =>
    [for (final (i, m) in muscles.indexed) i == 0 ? m.name : m.name.toLowerCase()].join(', ');

String plural(int count, String word) => '$count $word${count == 1 ? '' : 's'}';

String capitalised(String text) => text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// "today", "yesterday", "Saturday" or "21 December".
String dayText(int ms, DateTime now) {
  final then = DateTime.fromMillisecondsSinceEpoch(ms);
  // Counted on the calendar, so a late evening and an early morning are a day apart.
  final days = DateTime.utc(now.year, now.month, now.day).difference(DateTime.utc(then.year, then.month, then.day));
  return switch (days.inDays) {
    0 => 'today',
    1 => 'yesterday',
    > 1 && < 7 => _weekdays[then.weekday - 1],
    _ => '${then.day} ${_months[then.month - 1]}${then.year == now.year ? '' : ' ${then.year}'}',
  };
}

/// Whole reps from 0 to 10000, or null.
int? parseReps(String text) {
  final value = text.trim();
  if (!RegExp(r'^\d+$').hasMatch(value)) return null;
  final reps = int.tryParse(value);
  return reps != null && reps <= 10000 ? reps : null;
}

/// Seconds from "45" or "1:30", up to a day, or null.
int? parseDuration(String text) {
  final match = RegExp(r'^(?:(\d{1,4}):([0-5]\d)|(\d{1,5}))$').firstMatch(text.trim());
  if (match == null) return null;
  final seconds = match[3] != null ? int.parse(match[3]!) : int.parse(match[1]!) * 60 + int.parse(match[2]!);
  return seconds <= 86400 ? seconds : null;
}

/// Metres from kilometres or miles, up to 1000 km, or null. A decimal comma works.
int? parseDistance(String text, {required bool miles}) {
  final value = text.trim().replaceAll(',', '.');
  if (!RegExp(r'^(\d+\.?\d*|\.\d+)$').hasMatch(value)) return null;
  final metres = double.parse(value) * (miles ? _metresPerMile : 1000);
  return metres <= 1000000 ? metres.round() : null;
}

String formatDistance(int metres, {required bool miles}) =>
    (metres / (miles ? _metresPerMile : 1000)).toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

String weightUnit(Settings s) => s.pounds ? 'lb' : 'kg';

String distanceUnit(Settings s) => s.miles ? 'mi' : 'km';

String seconds(int s) => formatClock(Duration(seconds: s));

String _weight(int grams, Kind kind, Settings s) {
  final sign = switch (kind) {
    Kind.bodyweightAdded => '+',
    Kind.bodyweightAssisted => '−',
    _ => '',
  };
  return '$sign${formatWeight(grams, pounds: s.pounds)} ${weightUnit(s)}';
}

/// "22.5 kg × 10", "12 reps", "2.5 km, 12:00".
String setText(Values v, Kind kind, Settings s) {
  final weight = v.weightGrams == null ? null : _weight(v.weightGrams!, kind, s);
  if (v.reps != null) return weight == null ? plural(v.reps!, 'rep') : '$weight × ${v.reps}';
  return [
    ?weight,
    if (v.distanceM != null) '${formatDistance(v.distanceM!, miles: s.miles)} ${distanceUnit(s)}',
    if (v.durationS != null) seconds(v.durationS!),
  ].join(', ');
}

/// One past session on a line. The same weight is written once: "22.5 kg × 10, 10, 8".
String sessionText(List<Values> sets, Kind kind, Settings s) {
  final weight = sets.firstOrNull?.weightGrams;
  if (weight != null && sets.every((v) => v.weightGrams == weight && v.reps != null)) {
    return '${_weight(weight, kind, s)} × ${sets.map((v) => v.reps).join(', ')}';
  }
  return sets.map((v) => setText(v, kind, s)).join(', ');
}

/// A rough length: each set and its rest, plus time to set up each exercise. To 5 minutes.
int routineMinutes(Routine routine) {
  var total = 0;
  for (final exercise in routine.exercises) {
    total += 150;
    for (final set in exercise.sets) {
      total += 45 + set.restS;
    }
  }
  return (total / 300).round().clamp(1, 1000) * 5;
}

String routineSummary(Routine routine) => routine.exercises.isEmpty
    ? 'No exercises'
    : '${plural(routine.exercises.length, 'exercise')}, about ${routineMinutes(routine)} min';
