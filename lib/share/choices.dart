/// How the picture was left last time: in a small file of the app, not with the training.
library;

import 'dart:convert';
import 'dart:io';

import 'package:fit_app/share/card.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

typedef Choices = ({Look look, Ground ground, Shape shape, OnIt on});

/// The first time: words, white, tall, and everything on it.
const Choices firstChoices = (look: Look.words, ground: Ground.light, shape: Shape.tall, on: everything);

/// Tests set it.
Future<Directory> Function() choicesFolder = getApplicationSupportDirectory;

Future<File> _file() async => File('${(await choicesFolder()).path}/share.json');

/// [first] is the ground of someone who has not chosen one: a workout's is orange.
Future<Choices> loadChoices({Ground first = Ground.light}) async {
  final unchosen = (look: firstChoices.look, ground: first, shape: firstChoices.shape, on: firstChoices.on);
  try {
    final file = await _file();
    if (!await file.exists()) return unchosen;
    final json = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    bool on(String key) => json[key] as bool? ?? true;
    T named<T extends Enum>(List<T> values, String key, T otherwise) => values.asNameMap()[json[key]] ?? otherwise;
    return (
      look: named(Look.values, 'look', Look.words),
      // A photo is picked each time, so the picture does not open waiting for one.
      ground: named([Ground.dark, Ground.light, Ground.none, Ground.orange], 'ground', first),
      shape: named(Shape.values, 'shape', Shape.tall),
      on: (weights: on('weights'), best: on('best'), date: on('date'), name: on('name')),
    );
  } on Object catch (e) {
    // Only how a picture looked: the first way again.
    debugPrint('Choices not read: $e');
    return unchosen;
  }
}

Future<void> keepChoices(Choices c) async {
  try {
    await (await _file()).writeAsString(
      jsonEncode({
        'look': c.look.name,
        'ground': c.ground.name,
        'shape': c.shape.name,
        'weights': c.on.weights,
        'best': c.on.best,
        'date': c.on.date,
        'name': c.on.name,
      }),
    );
  } on Object catch (e) {
    debugPrint('Choices not kept: $e');
  }
}
