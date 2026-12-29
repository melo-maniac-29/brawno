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

/// [progressOf] in one short word or two, for when there is room for no more.
String shortOf(TeamSession team, TeamMember member) {
  final state = member.state;
  if (team.away(member)) return 'Away';
  if (member.n == 0) return 'Joined';
  if (state.finished) return 'Done';
  final rest = team.restLeft(state);
  if (rest > 0) return formatSeconds(rest);
  return state.of == 0 ? 'Ready' : 'Set ${state.set + 1}';
}

final _equipment = RegExp(r'^(Barbell|Dumbbell|Cable|Machine|Smith machine|Kettlebell) (?=\S+ \S)');

String _without(String name) {
  final rest = name.replaceFirst(_equipment, '');
  return rest == name ? name : rest[0].toUpperCase() + rest.substring(1);
}

/// [name] without its equipment word, where that stays clear: two words or more remain, and none of
/// [others] would then be called the same.
String shortName(String name, Iterable<String> others) {
  final short = _without(name);
  final same = others.any((other) => other != name && _without(other).toLowerCase() == short.toLowerCase());
  return same ? name : short;
}

/// "Asha", "Asha and Ravi", "Asha, Ravi and Mo".
String together(List<String> names) =>
    names.length < 2 ? names.join() : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
