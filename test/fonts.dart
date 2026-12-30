import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The app's own letters and the icons, for tests where widths count. Without them every letter is a square.
Future<void> loadAppFonts() async {
  Future<ByteData> read(String path) => File(path).readAsBytes().then(ByteData.sublistView);
  final app = FontLoader('HankenGrotesk')
    ..addFont(read('assets/fonts/HankenGrotesk.ttf'))
    ..addFont(read('assets/fonts/HankenGrotesk-Italic.ttf'));
  await app.load();
  // Set by `flutter test`.
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) return;
  final icons = FontLoader('MaterialIcons')
    ..addFont(read('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf'));
  await icons.load();
}

/// The fonts for every test of a file.
void useAppFonts() => setUpAll(loadAppFonts);
