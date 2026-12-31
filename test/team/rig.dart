/// A phone in a team workout, for widget tests: the real core and workout, a service of fixed
/// answers and a socket the test speaks through.
library;

import 'package:fit_app/online/online.dart';
import 'package:fit_app/team/beside.dart';
import 'package:fit_app/team/session.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../library_support.dart' show LibraryTester;
import '../live_support.dart';
import '../online/fake.dart';
import '../support.dart';
import 'fake.dart';

const teamId = '11111111111111111111111111111111';
const asha = 'b0000000000000000000000000000000';
const ravi = 'c0000000000000000000000000000000';
const meera = 'd0000000000000000000000000000000';

class Rig {
  Rig({bool adult = true, String name = 'Me'}) {
    service.answers.addAll({
      'GET /v1/me': FakeService.me(adult: adult, name: name),
      'GET /v1/me/team': (Asked _) => {'team': info()},
      'GET /v1/me/invites': {'items': <Object>[], 'next': null},
      'GET /v1/me/friends': {
        'items': [
          {'id': asha, 'handle': 'asha', 'name': 'Asha Menon'},
          {'id': ravi, 'handle': null, 'name': 'Ravi'},
        ],
        'next': null,
      },
      'POST /v1/teams': (Asked _) => info(),
      'POST /v1/teams/join': (Asked _) => info(),
      'POST /v1/teams/look': {'id': teamId, 'host': 'Asha Menon', 'plan': plan},
      'PUT /v1/teams/$teamId/invites/$asha': null,
      'DELETE /v1/teams/$teamId': null,
      'DELETE /v1/teams/$teamId/members/${FakeService.myId}': null,
      'DELETE /v1/teams/$teamId/members/$asha': null,
    });
  }

  final service = FakeService();
  final socket = FakeSocket();
  final memo = FakeMemo();

  /// Whether this phone started the session.
  var hosting = true;

  Map<String, Object?> info() => {
    'id': teamId,
    'host': hosting,
    if (hosting) 'code': 'K7MQ2XPA',
    if (hosting) 'link': 'https://service.test/t/K7MQ2XPA',
    'ends_at': clock + 6 * 3600 * 1000,
  };

  static const plan = {
    'format': 1,
    'title': 'Push together',
    'place': 'gym',
    'days': 1,
    'routines': [
      {
        'name': 'Push together',
        'exercises': [
          {
            'id': bench,
            'sets': [
              {
                'count': 3,
                'reps': [8, 8],
                'rest': 90,
              },
            ],
          },
          {
            'id': pulldown,
            'sets': [
              {
                'count': 1,
                'reps': [12, 12],
                'rest': 90,
              },
            ],
          },
        ],
      },
    ],
  };

  /// Signs in and makes [team] the app's, until the end of the test.
  Future<void> open(WidgetTester tester, {bool adult = true}) async {
    await tester.runAsync(() async {
      online = await signedIn(service, adult: adult);
      team = TeamSession(online!, memo: memo, dial: socket.dial, settle: const Duration(milliseconds: 1));
      await team!.load();
      beside = Beside(team!);
    });
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    beside?.dispose();
    beside = null;
    team?.dispose();
    team = null;
    online = null;
  }

  Map<String, Object?> member(String id, String name, {int n = 1, bool here = true, Map<String, Object?>? state}) => {
    'id': id,
    'name': name,
    'handle': null,
    'here': here,
    'n': n,
    'at': clock,
    'state': state ?? <String, Object?>{},
  };

  /// Asha resting after a set, Ravi finished, Meera not begun.
  List<Map<String, Object?>> get others => [
    member(
      asha,
      'Asha Menon',
      state: {
        'exercise': 0,
        'set': 1,
        'of': 3,
        'rest_until': clock + 47000,
        'exercises': [
          {
            'slot': 0,
            'sets': [
              {'set': 0, 'weight_g': 22500, 'reps': 8},
            ],
          },
        ],
      },
    ),
    member(
      ravi,
      'Ravi',
      state: {
        'exercise': 1,
        'set': 0,
        'of': 1,
        'finished': true,
        'exercises': [
          {
            'slot': 1,
            'swapped': 'barbell-squat',
            'sets': [
              {'set': 0, 'reps': 10},
            ],
          },
        ],
      },
    ),
    member(meera, 'Meera Krishnan', n: 0, here: false),
  ];

  void welcome({List<Map<String, Object?>> others = const [], bool amHost = true, Map<String, Object?>? routine}) =>
      socket.line.hear({
        'type': 'welcome',
        'v': 1,
        'you': FakeService.myId,
        'host': amHost ? FakeService.myId : asha,
        'now': clock,
        'ends_at': clock + 6 * 3600 * 1000,
        'plan': routine ?? plan,
        'members': [member(FakeService.myId, 'Me', n: 0), ...others],
      });

  /// A workout running in a team workout, heard from.
  Future<void> join(WidgetTester tester, {bool withOthers = true, bool host = true}) async {
    hosting = host;
    final routine = await tester.core(
      () => saveRoutine([
        item(bench, List.filled(3, planned(grams: 22500, reps: 8))),
        item(pulldown, [planned(grams: 45000, reps: 12)]),
      ], name: 'Push together'),
    );
    await tester.runAsync(() async {
      await live.start(routine);
      await team!.start();
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    welcome(others: withOthers ? others : const [], amHost: host);
    await tester.answer();
  }
}
