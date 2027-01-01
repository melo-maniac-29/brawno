/// Every picture the app can ask for is there, and no other: a new plan cannot forget its pictures.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Object? _read(String path) => jsonDecode(File(path).readAsStringSync());

/// The names of the files in [folder], without `.webp`.
Set<String> _files(String folder) => {
  for (final file in Directory(folder).listSync())
    if (file.path.endsWith('.webp')) file.uri.pathSegments.last.replaceAll('.webp', ''),
};

/// Each exercise of the ready plans, warm-up and stretch included, and each one that stands in.
Set<String> _planned() => {
  for (final file in Directory('assets/plans').listSync())
    for (final routine in (_read(file.path) as Map)['routines'] as List)
      for (final exercise in (routine as Map)['exercises'] as List) ...[
        (exercise as Map)['id'] as String,
        ...((exercise['swaps'] ?? const []) as List).cast<String>(),
      ],
};

/// What "Machine taken?" can offer for those beside their own stand-ins. See tool/thumbs/README.md.
Set<String> _offered() => (_read('tool/thumbs/offers.json') as List).cast<String>().toSet();

void main() {
  test('every exercise of a ready plan, every stand-in and every offer has its moving picture', () {
    final wanted = {..._planned(), ..._offered()};
    expect(wanted.difference(_files('assets/loops')), isEmpty);
    expect(_files('assets/loops').difference(wanted), isEmpty);
    expect(Directory('assets/loops_large').existsSync(), isFalse);
  });

  test('every exercise has a still', () {
    final ids = {for (final e in _read('assets/catalog.json') as List) (e as Map)['id'] as String};
    expect(ids.difference(_files('assets/thumbs')), isEmpty);
  });

  // Chrome writes the sRGB profile into each picture it renders, which is what a phone assumes anyway.
  test('no picture carries a colour profile', () {
    final carrying = [
      for (final folder in ['body', 'face', 'loops', 'thumbs'])
        for (final file in Directory('assets/$folder').listSync())
          if (file is File && latin1.decode(file.readAsBytesSync().take(64).toList()).contains('ICCP')) file.path,
    ];
    expect(carrying, isEmpty, reason: 'webpmux -strip icc <file> -o <file>');
  });
}
