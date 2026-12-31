/// What the team service sends and takes: `rust/api/src/team.rs` written again in Dart, as
/// `lib/online/api.dart` does for the rest. `test/team/story_test.dart` holds it to the real one.
library;

import 'package:fit_app/src/rust/third_party/fit_core/model.dart' show Section;

/// The exercise named for one the others cannot know.
const otherExercise = 'other';

/// The session you are in.
class TeamInfo {
  const TeamInfo({required this.id, required this.host, this.code, this.link, required this.endsAt});
  TeamInfo.fromJson(Map<String, dynamic> json)
    : this(
        id: json['id'] as String,
        host: json['host'] as bool,
        code: json['code'] as String?,
        link: json['link'] as String?,
        endsAt: json['ends_at'] as int,
      );
  final String id;

  /// Whether you started it. Only then are there [code] and [link].
  final bool host;
  final String? code, link;
  final int endsAt;
}

/// One done set, as others see it.
class TeamSet {
  const TeamSet(this.set, {this.weightG, this.reps, this.seconds, this.metres});
  TeamSet.fromJson(Map<String, dynamic> json)
    : this(
        json['set'] as int,
        weightG: json['weight_g'] as int?,
        reps: json['reps'] as int?,
        seconds: json['seconds'] as int?,
        metres: json['metres'] as int?,
      );
  final int set;
  final int? weightG, reps, seconds, metres;

  Map<String, Object?> toJson() => {
    'set': set,
    'weight_g': ?weightG,
    'reps': ?reps,
    'seconds': ?seconds,
    'metres': ?metres,
  };
}

/// The done sets at one place of the routine, or beyond it.
class TeamDone {
  const TeamDone(this.slot, this.sets, {this.swapped});
  TeamDone.fromJson(Map<String, dynamic> json)
    : this(json['slot'] as int, [
        for (final s in json['sets'] as List? ?? const []) TeamSet.fromJson(s as Map<String, dynamic>),
      ], swapped: json['swapped'] as String?);
  final int slot;
  final List<TeamSet> sets;

  /// What is done there instead of the routine's exercise.
  final String? swapped;

  Map<String, Object?> toJson() => {
    'slot': slot,
    'swapped': ?swapped,
    'sets': [for (final s in sets) s.toJson()],
  };
}

/// What one person says about their own workout.
class TeamState {
  const TeamState({
    this.exercise = 0,
    this.set = 0,
    this.of = 0,
    this.restUntil,
    this.finished = false,
    this.doing,
    this.hideWeights = false,
    this.exercises = const [],
  });
  TeamState.fromJson(Map<String, dynamic> json)
    : this(
        exercise: json['exercise'] as int? ?? 0,
        set: json['set'] as int? ?? 0,
        of: json['of'] as int? ?? 0,
        restUntil: json['rest_until'] as int?,
        finished: json['finished'] as bool? ?? false,
        doing: json['doing'] as String?,
        hideWeights: json['hide_weights'] as bool? ?? false,
        exercises: [
          for (final e in json['exercises'] as List? ?? const []) TeamDone.fromJson(e as Map<String, dynamic>),
        ],
      );

  /// The place in the routine and the set there, from 0, and how many sets it has.
  final int exercise, set, of;

  /// By the service's clock.
  final int? restUntil;
  final bool finished, hideWeights;
  final String? doing;
  final List<TeamDone> exercises;

  /// What finishing the workout says, under the hide setting of that moment.
  TeamState done({required bool hideWeights}) => TeamState(
    exercise: exercise,
    set: set,
    of: of,
    finished: true,
    doing: doing,
    hideWeights: hideWeights,
    exercises: hideWeights
        ? [
            for (final e in exercises)
              TeamDone(e.slot, [
                for (final s in e.sets) TeamSet(s.set, reps: s.reps, seconds: s.seconds, metres: s.metres),
              ], swapped: e.swapped),
          ]
        : exercises,
  );

  Map<String, Object?> toJson() => {
    'exercise': exercise,
    'set': set,
    'of': of,
    'rest_until': restUntil,
    'finished': finished,
    'doing': doing,
    'hide_weights': hideWeights,
    'exercises': [for (final e in exercises) e.toJson()],
  };
}

class TeamMember {
  const TeamMember({
    required this.id,
    required this.name,
    this.avatar = '',
    required this.here,
    required this.n,
    this.at = 0,
    required this.state,
  });
  TeamMember.fromJson(Map<String, dynamic> json)
    : this(
        id: json['id'] as String,
        name: json['name'] as String,
        avatar: json['avatar'] as String? ?? '',
        here: json['here'] as bool,
        n: json['n'] as int,
        at: json['at'] as int? ?? 0,
        state: TeamState.fromJson(json['state'] as Map<String, dynamic>),
      );
  final String id, name;

  /// Empty where they have none, or the service says none.
  final String avatar;

  /// Whether their phone is connected.
  final bool here;

  /// 0 until their phone has said something.
  final int n;

  /// When their phone last said something, by the service's clock.
  final int at;
  final TeamState state;
}

enum Cheer {
  go('Go!'),
  nice('Nice!'),
  strong('Strong!');

  const Cheer(this.words);
  final String words;
}

/// Someone who asks you to train with them.
class TeamInvite {
  const TeamInvite({required this.team, required this.from});
  TeamInvite.fromJson(Map<String, dynamic> json)
    : this(team: json['team'] as String, from: (json['from'] as Map)['name'] as String);
  final String team, from;
}

/// How an exercise is named to the others and shown by them.
typedef OwnNamed = ({String name, bool timed});

/// The routine the session started with, from its plan file.
class TeamRoutine {
  TeamRoutine(Map<String, dynamic> plan)
    : file = plan,
      name = ((plan['routines'] as List).first as Map)['name'] as String,
      ids = [
        for (final e in ((plan['routines'] as List).first as Map)['exercises'] as List) (e as Map)['id'] as String,
      ],
      parts = [
        for (final e in ((plan['routines'] as List).first as Map)['exercises'] as List)
          switch ((e as Map)['part']) {
            'warm-up' => Section.warmUp,
            'stretch' => Section.stretch,
            _ => Section.workout,
          },
      ],
      reps = [
        for (final e in ((plan['routines'] as List).first as Map)['exercises'] as List)
          {
            for (final s in (e as Map)['sets'] as List)
              if ((s as Map)['reps'] case final List<dynamic> range when range.isNotEmpty)
                range.first == range.last ? '${range.first}' : '${range.first}–${range.last}',
          }.join(', '),
      ],
      sets = [
        for (final e in ((plan['routines'] as List).first as Map)['exercises'] as List)
          ((e as Map)['sets'] as List).fold(0, (n, s) => n + ((s as Map)['count'] as int? ?? 1)),
      ],
      own = {
        for (final e in plan['exercises'] as List? ?? const [])
          (e as Map)['id'] as String: (
            name: e['name'] as String,
            timed: const {'duration', 'distance-duration'}.contains(e['kind']),
          ),
      };

  final Map<String, dynamic> file;
  final String name;

  /// The exercise at each place, as the file names it, and how many sets it has.
  final List<String> ids;
  final List<int> sets;
  final List<Section> parts;

  /// The planned reps at each place, such as "8–12"; empty where none are.
  final List<String> reps;

  /// The exercises the file itself describes.
  final Map<String, OwnNamed> own;
}
