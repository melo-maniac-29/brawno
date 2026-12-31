/// A phone with a trainer, or with clients, for the tests of the coaching screens. The service is
/// stood in for by fixed answers; what the phone holds is put there through the core.
library;

import 'dart:convert';
import 'dart:io';

import 'package:fit_app/coach/coach.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/week/week.dart';
import 'package:flutter_test/flutter_test.dart';

import '../library_support.dart';
import '../online/fake.dart';

const me = FakeService.myId;
const code = 'K7M2QX9TBA';

String _id(int n) => n.toRadixString(16).padLeft(32, '0');

Map<String, Object?> _plan(String title, Map<int, String> days) {
  final names = days.values.toSet().toList();
  return {
    'format': 1,
    'title': title,
    'about': '',
    'place': 'gym',
    'days': days.length,
    'week': [for (var i = 0; i < 7; i++) days.containsKey(i) ? names.indexOf(days[i]!) : null],
    'routines': [
      for (final name in names)
        {
          'name': name,
          'exercises': [
            {
              'id': 'bodyweight-squat',
              'sets': [
                {
                  'count': 3,
                  'reps': [8, 12],
                  'rest': 90,
                },
              ],
            },
          ],
        },
    ],
  };
}

Map<String, Object?> _clients(List<({String name, int planned, int done})> list, DateTime now) => {
  'items': [
    for (final (i, client) in list.indexed)
      {
        'relation': '${i + 1}',
        'person': {'id': _id(i + 1), 'name': client.name},
        'from_ms': weekStart(now).millisecondsSinceEpoch,
        'sharing': {'history': false, 'weight': true, 'notes': false},
        'summary': {
          'last_trained': now.millisecondsSinceEpoch,
          'week_of': dateText(weekStart(now)),
          'planned': client.planned,
          'done': client.done,
        },
      },
  ],
  'next': null,
  'active': list.length,
};

/// Starts coaching over a fake service for the one signed in, and ends it with the test.
Future<({Coaching part, FakeService service, String folder})> coachingPhone(
  WidgetTester tester, {
  bool adult = true,
  FakeService? service,
}) async {
  final fake = service ?? FakeService();
  final (folder, part) = await tester.core(() async {
    final online_ = await signedIn(fake, adult: adult);
    online = online_;
    final folder = await Directory.systemTemp.createTemp('coach_test');
    final part = Coaching(online_);
    await part.start(folder.path);
    return (folder, part);
  });
  coaching = part;
  addTearDown(() {
    part.dispose();
    coaching = null;
    online = null;
    folder.deleteSync(recursive: true);
  });
  return (part: part, service: fake, folder: folder.path);
}

/// Gives the person a trainer and a week, and lets the trainer have changed [changed] days of it.
Future<void> haveTrainer(WidgetTester tester, Coaching part, {String name = 'Rahul'}) async {
  await tester.core(() async {
    final from = weekStart(today());
    await store.coachMineSet(
      account: me,
      mine: jsonEncode({
        'trainer': {
          'relation': '1',
          'person': {'id': _id(99), 'name': name},
          'from_ms': from.millisecondsSinceEpoch,
          'sharing': {'history': false, 'weight': false, 'notes': false},
        },
        'invites': <Object>[],
      }),
    );
    final day = today().weekday - 1;
    final other = (day + 1) % 7;
    final before = _plan('Strength', {day: 'Push', other: 'Legs'});
    final after = _plan('Strength', {day: 'Push', other: 'Back and arms'});
    Map<String, Object?> slot(int version, Object value, Object? was) => {
      'key': 'week',
      'version': version,
      'author': 'trainer',
      'at': from.millisecondsSinceEpoch,
      'value': value,
      'as_week': false,
      'was': was,
      'was_as_week': false,
      'asked': false,
    };
    for (final (version, value, was) in [(1, before, null), (2, after, before)]) {
      await store.coachApply(
        account: me,
        answer: jsonEncode({
          'relation': '1',
          'seq': version,
          'slots': [slot(version, value, was)],
          'log': <Object>[],
          'lost': <Object>[],
          'weights': <Object>[],
        }),
        today: dateText(today()),
        nowMs: DateTime.now().millisecondsSinceEpoch,
      );
    }
    await part.load();
  });
}

/// Gives the person clients: Anu has a week, a workout and a body weight; the others a summary.
Future<void> haveClients(WidgetTester tester, Coaching part, {int extra = 0}) async {
  await tester.core(() async {
    final now = today();
    final day = now.weekday - 1;
    int bit(int d) => 1 << d;
    final all = bit(day) | bit((day + 2) % 7);
    final list = [
      (name: 'Anu', planned: all, done: bit(day)),
      (name: 'Vishnu', planned: 0x7f, done: 0),
      (name: 'Meera Krishnan', planned: bit(day), done: 0),
      for (var i = 0; i < extra; i++) (name: 'Client $i', planned: 0, done: 0),
    ];
    await store.bookSaveClients(account: me, pages: [jsonEncode(_clients(list, now))]);
    await store.bookApplyTraining(
      account: me,
      relation: '1',
      answer: jsonEncode({
        'relation': '1',
        'seq': 1,
        'slots': [
          {
            'key': 'week',
            'version': 1,
            'author': 'client',
            'at': now.millisecondsSinceEpoch,
            'value': _plan('My week', {day: 'Push', (day + 2) % 7: 'Legs'}),
            'as_week': false,
            'was': null,
            'was_as_week': false,
            'asked': false,
          },
        ],
        'log': <Object>[],
        'lost': <Object>[],
        'weights': [
          {'at_ms': now.millisecondsSinceEpoch, 'grams': 72500},
        ],
      }),
    );
    final start = now.add(const Duration(minutes: 1)).millisecondsSinceEpoch;
    await store.bookApplyLog(
      account: me,
      relation: '1',
      answer: jsonEncode({
        'relation': '1',
        'after': 1,
        'more': false,
        'items': [
          {
            'uid': _id(7),
            'workout': {
              'uid': _id(7),
              'started_ms': start,
              'ended_ms': start + 2400000,
              'date': dateText(now),
              'name': 'Push',
              'exercises': [
                {
                  'id': 'bodyweight-squat',
                  'name': 'Bodyweight squat',
                  'sets': [
                    {'type': 'normal', 'reps': 10},
                  ],
                },
              ],
            },
          },
        ],
      }),
    );
    await part.load();
  });
}

Map<String, Object?> _slot(String key, int version, Object? value, Object? was, {bool asked = false}) => {
  'key': key,
  'version': version,
  'author': 'trainer',
  'at': weekStart(today()).millisecondsSinceEpoch,
  'value': value,
  'as_week': false,
  'was': was,
  'was_as_week': false,
  'asked': asked,
};

String _answer(int seq, List<Map<String, Object?>> slots) => jsonEncode({
  'relation': '1',
  'seq': seq,
  'slots': slots,
  'log': <Object>[],
  'lost': <Object>[],
  'weights': <Object>[],
});

/// Anu asks for two changes back: a day of the week that was rest, and the date after it, which
/// was rest too. Gives the names of the two days.
Future<(String, String)> haveAsks(WidgetTester tester, Coaching part) async {
  final day = today().weekday - 1;
  final free = (day + 1) % 7;
  final other = (day + 3) % 7;
  // Next week's, on a weekday of its own.
  final date = today().add(const Duration(days: 10));
  await tester.core(() async {
    final week = _plan('My week', {day: 'Push', (day + 2) % 7: 'Legs'});
    final changed = _plan('My week', {day: 'Push', (day + 2) % 7: 'Legs', free: 'Arms'});
    final one = _plan('Easy', {0: 'Easy day'});
    await store.bookApplyTraining(
      account: me,
      relation: '1',
      answer: _answer(3, [
        _slot('week', 2, changed, week, asked: true),
        _slot('date:${dateText(date)}', 3, one, null, asked: true),
      ]),
    );
    await part.load();
  });
  expect(other, isNot(free));
  return (weekdayNames[free], weekdayNames[date.weekday - 1]);
}

/// The trainer's plan [title] arrives on the client's phone, with [workout] on every day.
Future<void> givePlan(WidgetTester tester, Coaching part, String title, String workout) async {
  await tester.core(() async {
    final plan = _plan(title, {for (var i = 0; i < 7; i++) i: workout});
    await store.coachApply(
      account: me,
      answer: _answer(5, [_slot('week', 5, plan, null)]),
      today: dateText(today()),
      nowMs: DateTime.now().millisecondsSinceEpoch,
    );
    await part.load();
  });
}

/// Anu's own change of day [day] of their week arrives on the trainer's phone.
Future<void> clientChanged(Coaching part, int day, String workout, {int? also}) async {
  await store.bookApplyTraining(
    account: me,
    relation: '1',
    answer: _answer(7, [
      {
        ..._slot('week', 7, _plan('My week', {day: workout, ?also: workout}), null),
        'author': 'client',
      },
    ]),
  );
  await part.load();
}

/// The trainer's [workout] for the one day [date] arrives on the client's phone.
Future<void> haveDateChanged(WidgetTester tester, Coaching part, DateTime date, String workout) async {
  await tester.core(() async {
    final plan = _plan('Only this', {0: workout});
    await store.coachApply(
      account: me,
      answer: _answer(9, [_slot('date:${dateText(date)}', 9, plan, null)]),
      today: dateText(today()),
      nowMs: DateTime.now().millisecondsSinceEpoch,
    );
    await part.load();
  });
}
