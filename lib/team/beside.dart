/// What the pages of a team workout need besides the session: who it is with, kept with the workout,
/// a leave that can still be taken back, and the cheers there are left to give. It only listens:
/// nothing here holds up the workout.
library;

import 'dart:async';

import 'package:fit_app/online/person_page.dart' show pictureOf;
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' show WorkoutPerson;
import 'package:fit_app/team/session.dart';
import 'package:fit_app/team/wire.dart';
import 'package:fit_app/team/words.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:material_ui/material_ui.dart';

/// Null when there is no [team].
Beside? beside;

/// How long "Leave the others" can be taken back, unless the note that offers it stays longer.
const _takeBack = Duration(seconds: 6);

/// The most cheers one gives in a workout.
const cheersInAWorkout = 20;

/// Someone this workout was trained with: what they last said, where it is still known, and whether
/// they have gone since.
typedef Companion = ({String id, String name, String avatar, TeamState? state, int n, bool gone});

int setsOf(TeamState? state) => state == null ? 0 : state.exercises.fold(0, (sum, e) => sum + e.sets.length);

class Beside extends ChangeNotifier {
  Beside(this.session, {LiveModel? workout}) : _given = workout {
    session.addListener(_note);
    _note();
  }

  final TeamSession session;
  final LiveModel? _given;
  LiveModel get _live => _given ?? live;

  /// The workout [_seen] is of.
  int? _workout;
  var _seen = <String, Companion>{};
  String _kept = '';
  Future<void> _last = Future.value();
  var _cheered = 0;
  Timer? _leaving;
  var _held = false;
  var _disposed = false;

  /// Whether "Leave the others" was tapped and can still be taken back: nothing of them is shown.
  bool get leaving => _held;

  /// Whether that one has left is being sent: it was said already, in the note with "Undo".
  bool get saidLeft => _saidLeft;
  var _saidLeft = false;

  /// Those of [workout], while they are still in memory.
  List<Companion> companions(int workout) => workout == _workout ? [..._seen.values] : const [];

  int get cheersLeft => cheersInAWorkout - (_live.workout?.id == _workout ? _cheered : 0);

  void cheer(Cheer cheer, String to) {
    if (cheersLeft <= 0 || !session.connected) return;
    _cheered++;
    session.cheer(cheer, to: to);
    notifyListeners();
  }

  void _note() {
    final id = _live.workout?.id;
    if (id == null) return;
    if (!session.attached) {
      // Over for me while my workout goes on: what they do from here on is not heard.
      if (id == _workout) {
        _seen.updateAll(
          (_, one) => (id: one.id, name: one.name, avatar: one.avatar, state: one.state, n: one.n, gone: true),
        );
      }
      return;
    }
    if (id != _workout) {
      _workout = id;
      _seen = {};
      _kept = '';
      _cheered = 0;
      _queue(() => _recall(id));
    }
    // Cut off, the last that was heard stays.
    if (!session.connected) return;
    final here = {for (final m in session.others) m.id: m};
    // Who went before doing a set was not trained with.
    _seen.removeWhere((key, one) => !here.containsKey(key) && one.state != null && setsOf(one.state) == 0);
    for (final MapEntry(:key, value: one) in _seen.entries.toList()) {
      if (!here.containsKey(key)) {
        _seen[key] = (id: one.id, name: one.name, avatar: one.avatar, state: one.state, n: one.n, gone: true);
      }
    }
    for (final m in here.values) {
      _seen[m.id] = (id: m.id, name: m.name, avatar: m.avatar, state: m.state, n: m.n, gone: false);
    }
    _queue(() => _keep(id));
  }

  /// Those kept before the app was closed in the middle of this workout.
  Future<void> _recall(int workout) async {
    final kept = await store.workoutPeople(id: workout);
    if (workout != _workout) return;
    _seen = {
      for (final p in kept) p.account: (id: p.account, name: p.name, avatar: '', state: null, n: 0, gone: false),
      ..._seen,
    };
    _kept = _key(kept.map((p) => (p.account, p.name)));
  }

  static String _key(Iterable<(String, String)> people) => people.join();

  Future<void> _keep(int workout) async {
    if (workout != _workout) return;
    // Trained with is who has done a set, or had before the app was last closed.
    final trained = [
      for (final p in _seen.values)
        if (p.state == null || setsOf(p.state) > 0) p,
    ];
    final key = _key(trained.map((p) => (p.id, p.name)));
    if (key == _kept) return;
    await store.setWorkoutPeople(
      id: workout,
      people: [for (final p in trained) WorkoutPerson(account: p.id, name: p.name)],
    );
    _kept = key;
  }

  /// One after another, and never in the way: a workout that is gone takes nobody.
  void _queue(Future<void> Function() job) {
    _last = _last.then((_) => job()).catchError((Object e) => debugPrint('team: who it was with not kept: $e'));
  }

  /// Leaves once it can no longer be taken back: [until] completes, or else after a few seconds.
  void leaveSoon({Future<void>? until}) {
    _held = true;
    _leaving?.cancel();
    _leaving = until == null ? Timer(_takeBack, leaveNow) : null;
    until?.then((_) => leaveNow());
    notifyListeners();
  }

  void stay() {
    _held = false;
    _leaving?.cancel();
    notifyListeners();
  }

  /// Sends a leave that was still held back, at once: the app may not get another chance.
  Future<void> leaveNow() async {
    if (!_held || _disposed) return;
    _held = false;
    _leaving?.cancel();
    _saidLeft = true;
    await session.leave();
    // Without a connection it says more by now, and that is left to be read.
    if (session.notice == youLeft) session.read();
    _saidLeft = false;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _leaving?.cancel();
    session.removeListener(_note);
    super.dispose();
  }
}

/// "Trained with Ayla and Marco.", under a finished workout; nothing where it was done alone.
class TrainedWith extends StatelessWidget {
  const TrainedWith(this.workout, {super.key, this.padding = EdgeInsets.zero});
  final int workout;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: store.workoutPeople(id: workout),
    builder: (context, found) {
      final names = [for (final p in found.data ?? const <WorkoutPerson>[]) p.name];
      if (names.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: padding,
        child: Text('Trained with ${together(names)}.', style: AppType.text.copyWith(color: context.colors.dim)),
      );
    },
  );
}

/// On Done: each with what they did. No order by sets, and no weights.
class Companions extends StatefulWidget {
  const Companions(this.workout, {super.key, this.padding = EdgeInsets.zero});
  final int workout;
  final EdgeInsets padding;

  @override
  State<Companions> createState() => _CompanionsState();
}

class _CompanionsState extends State<Companions> {
  late final Future<List<Companion>> _found = _read();

  /// As they were when last heard from; after a new start of the app, only who they were.
  Future<List<Companion>> _read() async {
    final held = beside?.companions(widget.workout) ?? const <Companion>[];
    if (held.isNotEmpty) return held;
    return [
      for (final p in await store.workoutPeople(id: widget.workout))
        (id: p.account, name: p.name, avatar: '', state: null, n: 0, gone: false),
    ];
  }

  static String? _did(Companion one) {
    final state = one.state;
    if (state == null) return null;
    if (one.n == 0) return 'Not started';
    if (!state.finished && !one.gone && state.of > 0) return 'Still training, set ${state.set + 1} of ${state.of}';
    // Still at the first one when last heard from: nothing to say.
    final sets = setsOf(state);
    return sets == 0 ? null : plural(sets, 'set');
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _found,
    builder: (context, found) {
      final all = found.data ?? const <Companion>[];
      if (all.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: widget.padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Semantics(header: true, child: Text('Together', style: AppType.weight(600, 17))),
            for (final one in all)
              MergeSemantics(
                child: Row(
                  spacing: 14,
                  children: [
                    if (!isBigText(context)) pictureOf(one.avatar, one.name, 44),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(one.name, style: AppType.weight(650, 17)),
                          if (_did(one) case final did?)
                            Text(did, style: AppType.text.copyWith(color: context.colors.dim)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      );
    },
  );
}
