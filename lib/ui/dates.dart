/// Days, months and times of day as people say them.
library;

import 'package:fit_app/ui/format.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// The first day of every week: in the calendar, in date pickers and in what is counted by week.
const weekStartsOn = DateTime.monday;

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// Monday first.
const weekdayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

/// The day, in local time, that a moment falls on.
DateTime dayOf(int ms) {
  final time = DateTime.fromMillisecondsSinceEpoch(ms);
  return DateTime(time.year, time.month, time.day);
}

int daysIn(DateTime month) => DateTime(month.year, month.month + 1, 0).day;

/// The headings of a calendar, in the order of its columns.
final weekdayLetters = [for (var i = 0; i < 7; i++) weekdayNames[(weekStartsOn - 1 + i) % 7][0]];

int _column(DateTime day) => (day.weekday - weekStartsOn) % 7;

/// Empty cells before the 1st in a calendar.
int leadingBlanks(DateTime month) => _column(DateTime(month.year, month.month));

/// The first day of the week [day] is in. Built from the date, so a clock change does not shift it.
DateTime weekStart(DateTime day) => DateTime(day.year, day.month, day.day - _column(day));

/// Tells Flutter's date pickers the same first day.
class _Localizations extends DefaultMaterialLocalizations {
  const _Localizations();

  @override
  int get firstDayOfWeekIndex => weekStartsOn % 7;
}

class _Delegate extends LocalizationsDelegate<MaterialLocalizations> {
  const _Delegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<MaterialLocalizations> load(Locale locale) => SynchronousFuture(const _Localizations());

  @override
  bool shouldReload(_Delegate old) => false;
}

const LocalizationsDelegate<MaterialLocalizations> weekStartLocalizations = _Delegate();

/// "December", or "December 2025" when that is not this year.
String monthName(DateTime month, DateTime now) =>
    month.year == now.year ? _months[month.month - 1] : '${_months[month.month - 1]} ${month.year}';

/// "Monday 21 December", with the year when that is not this year.
String fullDay(DateTime day, DateTime now) => '${weekdayNames[day.weekday - 1]} ${day.day} ${monthName(day, now)}';

/// "Today", "Yesterday", "Saturday" within the last week, otherwise the full day.
/// [inText] is the form for the middle of a sentence: "yesterday", "21 December".
String relativeDay(DateTime day, DateTime now, {bool inText = false}) {
  // Counted in UTC, where every day is 24 hours long.
  final ago = DateTime.utc(now.year, now.month, now.day).difference(DateTime.utc(day.year, day.month, day.day)).inDays;
  if (ago == 0) return inText ? 'today' : 'Today';
  if (ago == 1) return inText ? 'yesterday' : 'Yesterday';
  if (ago > 1 && ago < 7) return weekdayNames[day.weekday - 1];
  return inText ? '${day.day} ${monthName(day, now)}' : fullDay(day, now);
}

/// "18:05".
String timeOfDayText(int ms) {
  final time = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${'${time.hour}'.padLeft(2, '0')}:${'${time.minute}'.padLeft(2, '0')}';
}

/// "Mon 28 Dec, 18:05".
String momentText(int ms) {
  final day = dayOf(ms);
  final year = day.year == DateTime.now().year ? '' : ' ${day.year}';
  return '${weekdayNames[day.weekday - 1].substring(0, 3)} ${day.day} ${_months[day.month - 1].substring(0, 3)}'
      '$year, ${timeOfDayText(ms)}';
}

/// "48 min", "1 h 5 min". Never less than a minute.
String minutesText(Duration time) {
  final minutes = time.inMinutes < 1 ? 1 : time.inMinutes;
  if (minutes < 60) return '$minutes min';
  return minutes % 60 == 0 ? '${minutes ~/ 60} h' : '${minutes ~/ 60} h ${minutes % 60} min';
}

/// How many workouts [month] has, and whether none of its weeks went without one.
/// [workoutDays] has one entry per workout and may reach into the neighbouring
/// months, so that the weeks at both edges are complete.
({int count, bool everyWeek}) monthFacts(DateTime month, List<DateTime> workoutDays, DateTime now) {
  final current = month.year == now.year && month.month == now.month;
  final count = workoutDays.where((d) => d.year == month.year && d.month == month.month).length;
  final trained = {for (final day in workoutDays) weekStart(day)};
  final last = weekStart(current ? now : DateTime(month.year, month.month, daysIn(month)));
  var weeks = 0;
  for (var week = weekStart(month); !week.isAfter(last); week = DateTime(week.year, week.month, week.day + 7)) {
    if (trained.contains(week)) {
      weeks++;
    } else if (!(current && week == last)) {
      return (count: count, everyWeek: false); // A missed week is not something to point out.
    }
  }
  return (count: count, everyWeek: count > 0 && weeks >= 2);
}

/// One plain sentence or two about [month].
String monthSentence(DateTime month, List<DateTime> workoutDays, DateTime now) {
  final current = month.year == now.year && month.month == now.month;
  final (:count, :everyWeek) = monthFacts(month, workoutDays, now);
  if (count == 0) {
    return current ? 'No workouts yet this month.' : 'No workouts in ${monthName(month, now)}.';
  }
  final first = current
      ? '${plural(count, 'workout')} so far.'
      : '${plural(count, 'workout')} in ${monthName(month, now)}.';
  if (!everyWeek) return first;
  return '$first ${current ? "You haven't" : "You didn't"} miss${current ? 'ed' : ''} a week.';
}

/// The few words that stand beside the count of [month].
String monthWords(DateTime month, List<DateTime> workoutDays, DateTime now) {
  final current = month.year == now.year && month.month == now.month;
  final (:count, :everyWeek) = monthFacts(month, workoutDays, now);
  final word = count == 1 ? 'workout' : 'workouts';
  final when = current ? (everyWeek ? '' : ' so far') : ' in ${monthName(month, now)}';
  return '$word$when${everyWeek ? ', not one week missed' : ''}';
}
