/// How the others are put into words.
library;

import 'package:fit_app/team/session.dart';
import 'package:fit_app/team/wire.dart';
import 'package:fit_app/ui/format.dart';

/// Two letters that stand for a name.
String lettersOf(String name) {
  final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return '?';
  final two = words.length == 1 ? words.first.runes.take(2) : [words.first.runes.first, words.last.runes.first];
  return String.fromCharCodes(two).toUpperCase();
}

String nameOfExercise(TeamSession team, TeamState state) => team.exerciseName(state.exercise, state.doing);

/// "Set 2 of 3", "Resting 0:42", "Finished" or "Not started".
String progressOf(TeamSession team, TeamMember member) {
  final state = member.state;
  if (member.n == 0) return 'Not started';
  if (state.finished) return 'Finished';
  final rest = team.restLeft(state);
  if (rest > 0) return 'Resting ${formatSeconds(rest)}';
  return state.of == 0 ? 'Getting ready' : 'Set ${state.set + 1} of ${state.of}';
}

/// "Asha", "Asha and Ravi", "Asha, Ravi and Mo".
String together(List<String> names) =>
    names.length < 2 ? names.join() : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
