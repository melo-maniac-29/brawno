// assets/how.json: how to do every exercise in our plans, in a sentence or two, and its short name.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A longer name does not fit in the line under a day, so it gets a short one.
const _longestName = 18;

Object? _json(String path) => jsonDecode(File(path).readAsStringSync());

/// The exercises in our plans and everything that can stand in for them.
Set<String> _planned() => {
  for (final file in Directory('assets/plans').listSync().whereType<File>().where((f) => f.path.endsWith('.json')))
    for (final routine in (_json(file.path) as Map)['routines'] as List)
      for (final exercise in (routine as Map)['exercises'] as List) ...[
        (exercise as Map)['id'] as String,
        ...((exercise['swaps'] ?? const <Object?>[]) as List).cast<String>(),
      ],
};

/// Words that name a muscle, promise something or forbid something.
final _forbidden = RegExp(
  r"\b(abs?|abdominals?|adductors?|abductors?|biceps?|triceps?|cal(f|ves)|core|delts?|deltoids?|flexors?|glutes?"
  r'|hamstrings?|lats?|muscles?|obliques?|pecs?|pectorals?|quads?|quadriceps|rhomboids?|traps?|trapezius'
  r'|best|burns?|fat|faster|guarantee[ds]?|heal(s|thy)?|injur(y|ies)|pain(less)?|perfect(ly)?|results?|safe(ly)?'
  r"|stronger|tone[ds]?|weight loss|avoid|cannot|don['’]t|do not|must|never|no|not|stop|without)\b",
  caseSensitive: false,
);

void main() {
  final texts = (_json('assets/how.json') as Map).cast<String, Map<String, dynamic>>();
  final names = {for (final e in _json('assets/catalog.json') as List) (e as Map)['id'] as String: e['name'] as String};
  String? short(String id) => texts[id]!['short'] as String?;

  test('every exercise in our plans and every stand-in has a text, and nothing else has', () {
    final planned = _planned();
    expect(planned, isNotEmpty);
    expect(planned.difference(texts.keys.toSet()), isEmpty, reason: 'without a text');
    expect(texts.keys.toSet().difference(planned), isEmpty, reason: 'not in a plan');
    expect(texts.keys.where((id) => !names.containsKey(id)), isEmpty, reason: 'not in the catalog');
    for (final MapEntry(key: id, value: text) in texts.entries) {
      expect(text.keys.toSet().difference({'short', 'how'}), isEmpty, reason: id);
    }
  });

  test('a text is at most two sentences and 120 letters', () {
    for (final MapEntry(key: id, value: text) in texts.entries) {
      final how = text['how'] as String;
      expect(how.length, inInclusiveRange(1, 120), reason: '$id: $how');
      expect(how, matches(RegExp(r'^[A-Z][^.!?]*\.( [A-Z][^.!?]*\.)?$')), reason: id);
      expect(how, isNot(contains('  ')), reason: id);
    }
  });

  test('a text names no muscle, promises nothing and forbids nothing', () {
    for (final MapEntry(key: id, value: text) in texts.entries) {
      expect(_forbidden.stringMatch(text['how'] as String), isNull, reason: id);
    }
    // The list itself works.
    for (final bad in ["Don't lean back.", 'Don’t lean back.', 'Feel your glutes.', 'Never bounce.', 'It burns fat.']) {
      expect(_forbidden.hasMatch(bad), isTrue, reason: bad);
    }
  });

  test('no mistake of these exercises says the opposite of how they are done', () {
    final mistakes = {
      for (final e in _json('assets/catalog.json') as List)
        (e as Map)['id'] as String: [for (final m in e['mistakes'] as List) (m as Map)['label'] as String],
    };
    // Curling the hips up lifts the lower back, and a calf raise lifts the heels.
    expect(mistakes['reverse-crunch'], isNot(contains('Lower back lifts off the floor')));
    expect(mistakes['reverse-crunch'], contains('Lower back arches'));
    expect(mistakes['squat-to-calf-raise'], isNot(contains('Heels come off the floor')));
    expect(mistakes['reverse-pec-deck'], isNot(contains('Elbows bend into a press')));
    // How far someone gets in a stretch is not a mistake.
    expect(texts.keys.where((id) => mistakes[id]!.contains('Not far enough')), isEmpty);
  });

  test('two exercises never have the same text', () {
    expect({for (final text in texts.values) text['how']}, hasLength(texts.length));
  });

  test('a short name stands where the name is too long, and only there', () {
    for (final id in texts.keys) {
      expect(short(id) != null, names[id]!.length > _longestName, reason: '$id: ${names[id]}');
      if (short(id) case final name?) expect(name.length, inInclusiveRange(1, _longestName), reason: name);
    }
  });

  test('no two exercises go by the same name', () {
    String plain(String name) => name.toLowerCase().replaceAll('-', ' ');
    final taken = {for (final MapEntry(key: id, value: name) in names.entries) plain(name): id};
    for (final id in texts.keys) {
      final name = plain(short(id) ?? names[id]!);
      expect(taken.putIfAbsent(name, () => id), id, reason: name);
    }
  });
}
