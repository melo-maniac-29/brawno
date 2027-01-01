// The rest clock on the lock screen: what it says, and what its two buttons do.
import 'package:fit_app/app.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/rest_alert.dart';
import 'package:flutter_test/flutter_test.dart';

import '../live_support.dart';

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  useLiveModel();

  setUp(() async {
    await live.start(await upper());
    await live.complete(live.benchSets[0].id);
    await settle();
  });

  test('while a rest runs the clock names the next set with its numbers', () {
    expect(alert.at, 1090000);
    expect(alert.clock, 'Dumbbell press, set 2 of 3: 22.5 kg, 10 times');
  });

  test('a changed weight is on the clock too', () async {
    await live.setValues(live.benchSets[1].id, (v) => v.change(grams: 25000));
    await settle();
    expect(alert.clock, 'Dumbbell press, set 2 of 3: 25 kg, 10 times');
  });

  test('"+30 seconds" moves the end, and "Skip" ends the rest', () async {
    await restAction('more', live);
    await settle();
    expect(live.workout!.rest!.endsAtMs, 1120000);
    expect(alert.at, 1120000);
    await restAction('skip', live);
    await settle();
    expect(live.workout!.rest, isNull);
    expect((alert.at, alert.clock), (null, null));
  });

  test('a button pressed after the rest is over, or an unknown one, changes nothing', () async {
    await restAction('other', live);
    expect(live.workout!.rest!.endsAtMs, 1090000);
    await live.skipRest();
    await restAction('more', live);
    await restAction('skip', live);
    expect(live.workout!.rest, isNull);
    expect(live.done, 1);
  });

  test('a time being held has no clock to skip', () async {
    await live.discard();
    await live.start(
      await saveRoutine([
        item('elbow-side-plank', [planned(seconds: 30), planned(seconds: 30)]),
      ]),
    );
    await live.startHold(live.workout!.exercises.single.sets.first.id);
    await settle();
    expect(alert.at, isNotNull);
    expect(alert.clock, isNull);
  });

  test('without the permission nothing is posted and the rest is as it was', () async {
    await live.skipRest();
    await settle();
    alert.permitted = false;
    alert.log.clear();
    await live.complete(live.benchSets[1].id);
    await settle();
    expect(alert.log, isEmpty);
    expect(live.restLeft, const Duration(seconds: 90));
    expect(settings.value.noAlerts, false);
  });
}
