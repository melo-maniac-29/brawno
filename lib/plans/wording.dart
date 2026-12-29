/// How places and plans are written.
library;

import 'package:fit_app/online/api.dart' show PlanStatus;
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

/// How many are counted as training with a published plan.
String trainWithIt(int people) => people == 1 ? '1 person trains with it' : '$people people train with it';

/// Where a published plan stands, shortly.
String statusName(PlanStatus status) => switch (status) {
  PlanStatus.listed => 'Listed',
  PlanStatus.waiting => 'Waiting for review',
  PlanStatus.hidden => 'Hidden after reports',
  PlanStatus.rejected => 'Not accepted',
};
