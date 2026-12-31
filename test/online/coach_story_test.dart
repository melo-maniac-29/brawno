/// A trainer and a client, each a phone of their own, against the real service on this computer:
/// invite, accept, a week given, a workout done, a change, asked back, both ways without internet,
/// and the end. Like story_test.dart it runs only when asked:
///
///     BRAWNO_STORY=1 flutter test test/online/coach_story_test.dart
library;

import 'dart:convert';
import 'dart:io';

import 'package:fit_app/app.dart';
import 'package:fit_app/coach/coach.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/week/week.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support.dart';
import 'fake.dart';
import 'server.dart';

/// One phone: its files, its sign-in, and a way to take its internet away.
class _Phone {
  _Phone(Server server, this.folder, String sub) {
    online = Online(server.url, google: _Google(server, sub), vault: FakeVault(), send: _send);
  }

  final String folder;
  late final Online online;
  var offline = false;

  Future<Answer> _send(String method, Uri url, Map<String, String> headers, String? body) async {
    if (offline) throw const SocketException('offline');
    final client = HttpClient();
    try {
      final request = await client.openUrl(method, url);
      headers.forEach(request.headers.set);
      if (body != null) request.add(utf8.encode(body));
      final response = await request.close();
      return (status: response.statusCode, body: await response.transform(utf8.decoder).join());
    } finally {
      client.close();
    }
  }

  /// Takes this phone in hand: its data and its coaching are the ones in use until the step ends.
  /// Coaching is made anew, as when the app is started.
  Future<T> use<T>(Future<T> Function(Coaching part) step) async {
    await store.openStore(path: '$folder/data.db');
    final part = Coaching(online);
    await part.start(folder);
    coaching = part;
    try {
      return await step(part);
    } finally {
      await part.sync();
      part.dispose();
      coaching = null;
    }
  }
}

class _Google extends FakeGoogle {
  _Google(this.server, this.sub);
  final Server server;
  final String sub;

  @override
  Future<String?> idToken(String nonce) => server.token(sub, nonce);
}

Future<void> _signIn(_Phone phone, String name, {required int year}) async {
  final token = (await phone.online.askGoogle())!;
  await expectLater(phone.online.signIn(token), throwsA(isA<Problem>()));
  await phone.online.signIn(token, born: (year: year, month: 3));
  await phone.online.change('Profile', 'PUT', '/v1/me/profile', body: {'name': name, 'links': <Object>[]});
}

Routine _routine(String name, {int? grams}) => Routine(
  id: 0,
  name: name,
  exercises: [
    RoutineExercise(
      section: Section.workout,
      exerciseId: 'bodyweight-squat',
      notes: '',
      sets: [
        PlannedSet(
          setType: SetType.normal,
          target: Values(reps: 10, weightGrams: grams),
          restS: 90,
        ),
      ],
      alternatives: const [],
    ),
  ],
);

/// Saves [name] as a routine and puts it on [days] of the week in use, or of a new one.
Future<void> _week(String name, List<int> days, {int? grams}) async {
  final routine = await store.saveRoutine(routine: _routine(name, grams: grams));
  final slots = List<int?>.filled(7, null);
  for (final day in days) {
    slots[day] = routine;
  }
  final date = dateText(today());
  final week = await store.saveWeek(
    week: Week(id: 0, name: name, days: slots, active: false),
    todayDate: date,
  );
  await store.useWeek(id: week, todayDate: date);
}

Future<void> _train(DateTime at) async {
  final week = await activeWeek();
  final workout = await store.startWorkout(routineId: week!.days.nonNulls.first, nowMs: at.millisecondsSinceEpoch);
  for (final set in [for (final e in workout.exercises) ...e.sets]) {
    await store.completeSet(setId: set.id, nowMs: at.millisecondsSinceEpoch + 1000);
  }
  await store.finishWorkout(
    name: workout.name,
    notes: '',
    endedMs: at.millisecondsSinceEpoch + 60000,
    updateRoutine: false,
  );
}

Future<List<String?>> _names() async => weekNames((await activeWeek())!, (await loadRoutines()).byId);

void main() {
  useRealStore();
  final skip = Platform.environment['BRAWNO_STORY'] == null ? 'BRAWNO_STORY=1 runs it' : false;

  test(
    'invite, accept, give a week, train, change, ask back, work offline and end',
    () async {
      final server = await Server.start();
      addTearDown(server.stop);
      final folder = await Directory.systemTemp.createTemp('coach_story');
      addTearDown(() => folder.delete(recursive: true));
      final stamp = DateTime.now().microsecondsSinceEpoch;
      Future<_Phone> phone(String name, String person, int year) async {
        final made = _Phone(server, (await Directory('${folder.path}/$name').create()).path, '$name-$stamp');
        await store.openStore(path: '${made.folder}/data.db');
        await store.syncCatalog(
          catalogJson: await File('assets/catalog.json').readAsString(),
          kindsJson: await File('assets/kinds.json').readAsString(),
          commonJson: await File('assets/common.json').readAsString(),
        );
        await _signIn(made, person, year: year);
        return made;
      }

      final trainer = await phone('rahul', 'Rahul', 1985);
      final client = await phone('anu', 'Anu', 1996);
      final todays = today().weekday - 1;
      final now = DateTime.now();
      final monday = dateText(today());

      final code = await trainer.use((part) async => (await part.invite()).code);

      // The client has a week and an old workout, sees who asks, and accepts.
      await client.use((part) async {
        await _week('Mine', [todays], grams: 20000);
        await _train(now.subtract(const Duration(days: 3)));
        final from = await part.preview(code);
        expect(from.name, 'Rahul');
        await part.accept(code, history: false, weight: false, notes: false);
        expect(part.mine!.name, 'Rahul');
      });

      await trainer.use((part) async {
        await part.refresh();
        expect(part.clients.single.name, 'Anu');
        await part.open(part.clients.single);
        final anu = part.clients.single;
        final mine = trainer.online.accountId!;
        final history = await store.viewWorkouts(account: mine, relation: anu.relation, limit: 10);
        expect(history, isEmpty, reason: 'from before the first day');
        // A week of their own is given to them.
        final plan = Plan(
          title: 'Strength',
          about: '',
          author: '',
          place: Place.gym,
          days: 1,
          week: [for (var i = 0; i < 7; i++) i == todays ? 0 : null],
          routines: [_routine('Legs')],
        );
        await store.bookGive(account: mine, relation: anu.relation, plan: plan);
        await part.changed();
      });

      // It replaces theirs, which is kept. They train.
      await client.use((part) async {
        await part.sync(pull: true);
        expect((await _names())[todays], 'Legs');
        expect((await store.weeks()).map((w) => w.name), containsAll(['Mine', 'Strength']));
        expect(part.changes.single.key, 'week');
        await _train(now);
        await part.sync();
      });

      await trainer.use((part) async {
        await part.refresh();
        final anu = part.clients.single;
        expect(anu.done & (1 << todays), isNot(0));
        await part.open(anu);
        final mine = trainer.online.accountId!;
        expect(await store.viewWorkouts(account: mine, relation: anu.relation, limit: 10), hasLength(1));
        // Today becomes a rest day.
        await store.bookSetDay(account: mine, relation: anu.relation, day: todays, today: monday);
        await part.changed();
      });

      // The client sees it and asks for what was there.
      await client.use((part) async {
        await part.sync(pull: true);
        expect((await _names())[todays], isNull);
        final change = part.changes.firstWhere((c) => !c.seen);
        expect(change.days.single.old, 'Legs');
        await part.seen(change);
        await part.ask(change, true);
      });

      await trainer.use((part) async {
        final anu = part.clients.single;
        await part.open(anu);
        final mine = trainer.online.accountId!;
        final waiting = await store.bookWaiting(account: mine, relation: anu.relation, today: dateText(today()));
        expect(waiting.asked, ['week']);
        await store.bookAnswer(account: mine, relation: anu.relation, key: 'week', giveBack: true);
        await part.changed();
      });

      await client.use((part) async {
        await part.sync(pull: true);
        expect((await _names())[todays], 'Legs');
      });

      // Both without internet: the trainer changes a day, the client the same week, and trains.
      final other = (todays + 1) % 7;
      trainer.offline = client.offline = true;
      await trainer.use((part) async {
        final anu = part.clients.single;
        final mine = trainer.online.accountId!;
        await store.bookSwap(account: mine, relation: anu.relation, a: todays, b: other, today: monday);
        await part.changed();
        await part.sync();
        expect(part.clients.single.waiting, 1);
      });
      await client.use((part) async {
        final week = (await activeWeek())!;
        await store.saveWeek(
          week: Week(
            id: week.id,
            name: week.name,
            days: [...week.days]..[(todays + 2) % 7] = week.days[todays],
            active: true,
          ),
          todayDate: monday,
        );
        await _train(now.add(const Duration(minutes: 5)));
        await part.sync();
        expect(part.problem?.code, 'offline');
      });

      trainer.offline = false;
      await trainer.use((part) async {
        await part.sync();
        expect(part.clients.single.waiting, 0);
      });
      client.offline = false;
      await client.use((part) async {
        await part.sync(pull: true);
        final names = await _names();
        // The trainer's week stands where both changed it; what was done is all there.
        expect((names[todays], names[other]), (null, 'Legs'));
        expect(await store.workouts(limit: 10), hasLength(3));
        await part.sync();
      });
      await trainer.use((part) async {
        final anu = part.clients.single;
        await part.open(anu);
        final mine = trainer.online.accountId!;
        expect(await store.viewWorkouts(account: mine, relation: anu.relation, limit: 10), hasLength(2));
      });

      // The client ends it: the trainer's copy goes, and nothing of the client's does.
      await client.use((part) async {
        await part.end();
        expect(part.mine, isNull);
        expect(await store.workouts(limit: 10), hasLength(3));
        expect((await _names())[other], 'Legs');
      });
      await trainer.use((part) async {
        final anu = part.clients.single;
        await part.refresh();
        expect(part.clients, isEmpty);
        await expectLater(
          store.viewWorkouts(account: trainer.online.accountId!, relation: anu.relation, limit: 10),
          throwsA(anything),
        );
        expect(await store.workouts(limit: 10), isEmpty, reason: 'nothing of a client is the trainer’s own');
      });
      dataChanged.value++;
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
