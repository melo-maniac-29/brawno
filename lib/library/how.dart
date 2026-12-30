/// The short name of each exercise of our plans, and how to do it, from assets/how.json.
library;

import 'dart:convert';

import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;

var _texts = <String, dynamic>{};

/// Reads the texts, once, as the app starts.
void useHowTexts(String json) => _texts = jsonDecode(json) as Map<String, dynamic>;

String? _of(String id, String what) => (_texts[id] as Map<String, dynamic>?)?[what] as String?;

/// The name for a list. The exercise's own page has the full one.
String listName(Exercise e) => _of(e.id, 'short') ?? e.name;

/// The short name in a list of [all], and the full one where another of them has the same short one.
String nameAmong(Exercise e, Iterable<Exercise> all) {
  final short = listName(e);
  return all.any((o) => o.id != e.id && listName(o) == short) ? e.name : short;
}

/// How to do it in a sentence or two, for the exercises of our plans.
String? howText(Exercise e) => _of(e.id, 'how');
