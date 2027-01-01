import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Keeps the 3D files listed in the manifest in [folder], downloading the missing ones. Those listed
/// as bundled are copied out of the app's own assets/3d, so they work without a connection.
class ClipStore {
  ClipStore(this.folder, Map<String, dynamic> manifest, {HttpClient? client, AssetBundle? assets})
    : _read = (() => manifest),
      _client = client ?? (HttpClient()..connectionTimeout = const Duration(seconds: 15)),
      _assets = assets ?? rootBundle;

  /// From the text of assets/manifest.json, which is large: it is read when first asked for, not at start.
  ClipStore.text(this.folder, String json)
    : _read = (() => jsonDecode(json) as Map<String, dynamic>),
      _client = HttpClient()..connectionTimeout = const Duration(seconds: 15),
      _assets = rootBundle;

  final Directory folder;
  final Map<String, dynamic> Function() _read;

  /// The parsed assets/manifest.json.
  late final Map<String, dynamic> manifest = _read();

  final HttpClient _client;
  final AssetBundle _assets;
  late final _bundled = {...?(manifest['bundled'] as List?)?.cast<String>()};
  final _running = <String, Future<void>>{};

  /// Removes, once, what was kept from other movements than the manifest's, and notes where these come from. A
  /// corrected file can be as long as the old one, and later only the length is looked at.
  // shortcut: unchanged files go too and are fetched again, compare checksums if an update costs people too much data.
  late final Future<void> _fresh = () async {
    final from = File('${folder.path}/from');
    if (await from.exists() && await from.readAsString() == '${manifest['base']}') return;
    if (await folder.exists()) await folder.delete(recursive: true);
    await folder.create(recursive: true);
    await from.writeAsString('${manifest['base']}');
  }();

  /// The bytes of each file that are here or on their way.
  final _have = <String, int>{};

  /// Goes up as bytes arrive, so that [progress] can be asked again.
  final received = ValueNotifier(0);

  /// How much of this exercise's files is here, and how much they are in all.
  ({int got, int total}) progress(String exerciseId, {required bool female}) {
    var got = 0, total = 0;
    for (final path in manifest['clips'][exerciseId]?[female ? 'female' : 'male'] as List? ?? const []) {
      got += _have[path] ?? 0;
      total += manifest['files'][path]['size'] as int;
    }
    return (got: got, total: total);
  }

  /// Completes when every file of this exercise is on the phone and checked.
  Future<void> ensure(String exerciseId, {required bool female}) async {
    final paths = manifest['clips'][exerciseId]?[female ? 'female' : 'male'] as List?;
    if (paths == null) throw ArgumentError.value(exerciseId, 'exerciseId', 'has no clip');
    await Future.wait([for (final path in paths.cast<String>()) _once(path)]);
  }

  /// Removes the downloaded files.
  Future<void> clear() async {
    await Future.wait([for (final download in _running.values) download.catchError((_) {})]);
    _have.clear();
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
    await _fresh;
    final expected = manifest['files'][path] as Map<String, dynamic>;
    final target = File('${folder.path}/$path');
    if (await target.exists() && await target.length() == expected['size']) {
      _arrived(path, expected['size'] as int);
      return;
    }
    try {
      await _save(path, expected, target, _bundled.contains(path) ? await _asset(path) : await _download(path));
    } on Object {
      _have.remove(path);
      received.value++;
      rethrow;
    }
  }

  void _arrived(String path, int bytes) {
    _have[path] = bytes;
    received.value++;
  }

  Future<Uint8List> _asset(String path) async {
    final data = await _assets.load('assets/3d/$path');
    _arrived(path, data.lengthInBytes);
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }

  Future<Uint8List> _download(String path) async {
    const patience = Duration(seconds: 30);
    final request = await _client.getUrl(Uri.parse('${manifest['base']}$path'));
    final response = await request.close().timeout(patience);
    if (response.statusCode != 200) {
      await response.drain<void>();
      throw HttpException('$path: status ${response.statusCode}');
    }
    final buffer = BytesBuilder(copy: false);
    await response.timeout(patience).forEach((chunk) {
      buffer.add(chunk);
      _arrived(path, buffer.length);
    });
    return buffer.takeBytes();
  }

  Future<void> _save(String path, Map<String, dynamic> expected, File target, Uint8List bytes) async {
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
