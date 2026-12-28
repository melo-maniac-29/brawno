import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Keeps the 3D files listed in the manifest in [folder], downloading the missing ones.
class ClipStore {
  ClipStore(this.folder, this.manifest, {HttpClient? client})
    : _client = client ?? (HttpClient()..connectionTimeout = const Duration(seconds: 15));

  final Directory folder;

  /// The parsed assets/manifest.json.
  final Map<String, dynamic> manifest;

  final HttpClient _client;
  final _running = <String, Future<void>>{};

  /// Completes when every file of this exercise is on the phone and checked.
  Future<void> ensure(String exerciseId, {required bool female}) async {
    final paths = manifest['clips'][exerciseId]?[female ? 'female' : 'male'] as List?;
    if (paths == null) throw ArgumentError.value(exerciseId, 'exerciseId', 'has no clip');
    await Future.wait([for (final path in paths.cast<String>()) _once(path)]);
  }

  /// Removes the downloaded files.
  Future<void> clear() async {
    await Future.wait([for (final download in _running.values) download.catchError((_) {})]);
    for (final path in (manifest['files'] as Map).keys) {
      for (final file in [File('${folder.path}/$path'), File('${folder.path}/$path.part')]) {
        if (await file.exists()) await file.delete();
      }
    }
  }

  /// Callers that want the same file at the same time share one download.
  Future<void> _once(String path) => _running[path] ??= _fetch(path).whenComplete(() {
    _running.remove(path);
  });

  Future<void> _fetch(String path) async {
    final expected = manifest['files'][path] as Map<String, dynamic>;
    final target = File('${folder.path}/$path');
    if (await target.exists() && await target.length() == expected['size']) return;

    const patience = Duration(seconds: 30);
    final request = await _client.getUrl(Uri.parse('${manifest['base']}$path'));
    final response = await request.close().timeout(patience);
    if (response.statusCode != 200) {
      await response.drain<void>();
      throw HttpException('$path: status ${response.statusCode}');
    }
    final buffer = BytesBuilder(copy: false);
    await response.timeout(patience).forEach(buffer.add);
    final bytes = buffer.takeBytes();
    if (sha256.convert(bytes).toString() != expected['sha256']) {
      throw FormatException('$path: checksum does not match');
    }
    // Only a complete, checked file ever gets the final name.
    await target.parent.create(recursive: true);
    final part = File('${target.path}.part');
    await part.writeAsBytes(bytes, flush: true);
    await part.rename(target.path);
  }
}
