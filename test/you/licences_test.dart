import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the font is put on the licences page in one place', () {
    final places = [
      for (final file in Directory('lib').listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart') && file.readAsStringSync().contains('assets/fonts/OFL.txt')) file.path,
    ];
    expect(places, ['lib/you/licences.dart']);
  });
}
