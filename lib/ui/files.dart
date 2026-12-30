/// Files in and out of the app, over a small channel to Android: the share sheet, the system's
/// file picker and files other apps hand over. No storage permission is needed.
library;

import 'package:fit_app/ui/format.dart';
import 'package:flutter/services.dart';

const _files = MethodChannel('files');

/// The largest plan file, and the largest backup.
const planBytes = 256 * 1024;
const backupBytes = 64 * 1024 * 1024;

/// Hands [text] to another app as a file called [name], whose ending says what it is: .json or .csv.
Future<void> shareFile(String name, String text) => _call<void>('share', {'name': name, 'text': text});

/// Hands a PNG picture to another app. Only the picture: nothing about it is written beside it.
Future<void> sharePicture(String name, Uint8List png) => _call<void>('sharePicture', {'name': name, 'png': png});

/// A photo the person picks, or null if they pick none. It comes small, the right way up and
/// without what its file said about it.
Future<Uint8List?> pickPhoto() => _call<Uint8List>('photo', const {});

/// The text of a file the person picks, or null if they pick none. Larger files are refused.
Future<String?> openFile({int maxBytes = planBytes}) => _call<String>('open', {'maxBytes': maxBytes});

/// The text of a file another app handed over, once, or null.
Future<String?> takeReceivedFile({int maxBytes = planBytes}) async {
  try {
    return await _call<String>('takeReceived', {'maxBytes': maxBytes});
  } on MissingPluginException {
    return null;
  }
}

/// Calls [onFile] when a file arrives while the app is running; null stops that.
void onFileReceived(void Function()? onFile) => _files.setMethodCallHandler(
  onFile == null
      ? null
      : (call) async {
          if (call.method == 'received') onFile();
        },
);

Future<T?> _call<T>(String method, Map<String, Object> arguments) async {
  try {
    return await _files.invokeMethod<T>(method, arguments);
  } on PlatformException catch (e) {
    // The Android side writes plain words. `error` is what Flutter itself says of a crash there.
    throw StateError(e.code == 'error' ? phoneFailed : e.message ?? phoneFailed);
  }
}

/// A file name people can read, safe on any phone.
String fileName(String title) {
  final plain = title.replaceAll(RegExp(r'[^\p{L}\p{M}\p{N} _-]', unicode: true), ' ');
  final words = plain.trim().replaceAll(RegExp(r'\s+'), ' ');
  // A file name may hold 255 bytes, and a letter can take four.
  final short = String.fromCharCodes(words.runes.take(50)).trim();
  return '${short.isEmpty ? 'Plan' : short}.json';
}
