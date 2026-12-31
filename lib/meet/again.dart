/// "Again next Saturday", on Done after a workout with others.
library;

import 'package:fit_app/meet/make_page.dart';
import 'package:fit_app/meet/meet.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' show WorkoutPerson;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/week/week.dart';
import 'package:material_ui/material_ui.dart';

class AgainTogether extends StatelessWidget {
  const AgainTogether(this.workout, {super.key});
  final int workout;

  @override
  Widget build(BuildContext context) => meets == null
      ? const SizedBox.shrink()
      : FutureBuilder(
          future: store.workoutPeople(id: workout),
          builder: (context, found) {
            final with_ = found.data ?? const <WorkoutPerson>[];
            if (with_.isEmpty) return const SizedBox.shrink();
            final day = daysFrom(today(), 8).last;
            return Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                child: TextAction(
                  'Again next ${weekdayNames[day.weekday - 1]}',
                  () => openMake(
                    context,
                    day: day,
                    withWhom: [for (final p in with_) Person(id: p.account, handle: null, name: p.name)],
                  ),
                ),
              ),
            );
          },
        );
}
