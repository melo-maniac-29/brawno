import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('pictures are asked for by pictureId, or an own exercise has none', () {
    final wrong = [
      for (final file in Directory('lib').listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart') &&
            RegExp(r'ExerciseImage\([\w.!]*(exercise|\be)\.id\b').hasMatch(file.readAsStringSync()))
          file.path,
    ];
    expect(wrong, isEmpty);
  });
}
