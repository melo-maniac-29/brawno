/// Whether a newer version than this one can be had. The app does not install itself: this only says so.
library;

import 'dart:convert';
import 'dart:io';

import 'package:fit_app/online/site.dart';
import 'package:fit_app/you/settings_page.dart' show appVersion;
import 'package:flutter/foundation.dart';

/// The newest version when it is newer than this one, else null.
final newer = ValueNotifier<String?>(null);

/// Reads `app.json` of the website, a still file that costs the service nothing. Without internet, or with anything
/// odd in it, nothing is said.
Future<void> lookForNewer({String from = website, String mine = appVersion}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final answer = await (await client.getUrl(Uri.parse('$from/app.json')))
        .close()
        .timeout(const Duration(seconds: 10));
    if (answer.statusCode != 200) return;
    final text = await answer.transform(utf8.decoder).take(1).join().timeout(const Duration(seconds: 10));
    final theirs = (jsonDecode(text) as Map<String, dynamic>)['version'] as String;
    newer.value = isNewer(theirs, mine) ? theirs : null;
  } on Object catch (e) {
    debugPrint('No newer version looked for: $e');
  } finally {
    client.close(force: true);
  }
}

/// Of two versions like 1.10.0. Anything else is never newer.
bool isNewer(String theirs, String mine) {
  final shape = RegExp(r'^(\d{1,4})\.(\d{1,4})\.(\d{1,4})$');
  final a = shape.firstMatch(theirs), b = shape.firstMatch(mine);
  if (a == null || b == null) return false;
  for (var i = 1; i <= 3; i++) {
    final by = int.parse(a[i]!) - int.parse(b[i]!);
    if (by != 0) return by > 0;
  }
  return false;
}
