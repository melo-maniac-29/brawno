/// How places and plans are written.
library;

import 'package:fit_app/online/api.dart' show PlanStatus;
import 'package:fit_app/plans/plans.dart' show Start;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:fit_app/ui/format.dart';

/// As a choice: "Gym".
String placeName(Place place) => switch (place) {
  Place.gym => 'Gym',
  Place.dumbbells => 'Dumbbells',
  Place.none => 'No equipment',
};

/// In a sentence: "at the gym".
String placeWords(Place place) => switch (place) {
  Place.gym => 'at the gym',
  Place.dumbbells => 'with dumbbells',
  Place.none => 'without equipment',
};

String daysAWeek(int days) => '${plural(days, 'day')} a week';

/// Why this plan is offered: [asked] days were wanted and it has [offered]. Null at home when the
/// days are as asked, where the plan's own first sentence says enough.
String? offerReason(Place place, int asked, Start start, int offered) {
  if (start == Start.gently) {
    return asked == offered
        ? 'Slow and steady. A chair and a wall are enough, at the gym or at home.'
        : 'You asked for $asked days. This plan has $offered, with a day of rest in between.';
  }
  if (asked != offered) {
    final most = switch (place) {
      Place.gym => 'For the start',
      Place.dumbbells => start == Start.newToIt ? 'For the start' : 'With dumbbells',
      Place.none => 'Without equipment',
    };
    return 'You asked for $asked days. $most, $offered is the most we have.';
  }
  if (place != Place.gym) return null;
  return 'For the gym, ${daysAWeek(offered)}, ${start == Start.newToIt ? 'new to lifting' : 'already lifting'}.';
}

/// How many are counted as training with a published plan.
String trainWithIt(int people) {
  if (people == 1) return '1 person trains with it';
  return '${thousands(people)} people train with it';
}

/// Thousands apart: "1,240".
String thousands(int number) => '$number'.replaceAllMapped(RegExp(r'(?<=\d)(?=(\d{3})+$)'), (_) => ',');

/// Where a published plan stands, shortly.
String statusName(PlanStatus status) => switch (status) {
  PlanStatus.listed => 'Listed',
  PlanStatus.waiting => 'Waiting for review',
  PlanStatus.hidden => 'Hidden after reports',
  PlanStatus.rejected => 'Not accepted',
};
