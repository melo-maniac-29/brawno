import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:fit_app/library/clip_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const content = {
    'catalog.json': [1, 2, 3],
    'clips/a-male.bin': [4, 5, 6, 7],
  };
  late HttpServer server;
  late Directory folder;
  late Map<String, int> requests;
  var broken = false;

  ClipStore store({String? clipHash}) => ClipStore(folder, {
    'base': 'http://localhost:${server.port}/',
    'files': {
      for (final MapEntry(:key, :value) in content.entries)
        key: {
          'size': value.length,
          'sha256': key.startsWith('clips/') && clipHash != null ? clipHash : sha256.convert(value).toString(),
        },
    },
    'clips': {
      'a': {'male': content.keys.toList(), 'female': <String>[]},
    },
  });

  File file(String path) => File('${folder.path}/$path');

  setUp(() async {
    HttpOverrides.global = null;
    requests = {};
    broken = false;
    server = await HttpServer.bind('localhost', 0);
    server.listen((request) async {
      final path = request.uri.path.substring(1);
      requests[path] = (requests[path] ?? 0) + 1;
      final bytes = content[path]!;
      request.response.contentLength = bytes.length;
      if (broken) {
        // Promise the whole file, send half, then drop the connection.
        final socket = await request.response.detachSocket();
        socket.add(bytes.sublist(0, 1));
        await socket.flush();
        socket.destroy();
        return;
      }
      request.response.add(bytes);
      await request.response.close();
    });
    folder = await Directory.systemTemp.createTemp();
  });
  tearDown(() async {
    await server.close(force: true);
    await folder.delete(recursive: true);
  });

  test('a wrong checksum leaves no final file', () async {
    await expectLater(store(clipHash: 'bad').ensure('a', female: false), throwsFormatException);
    expect(file('clips/a-male.bin').existsSync(), isFalse);
  });

  test('a present file is not downloaded again', () async {
    final clips = store();
    await clips.ensure('a', female: false);
    await clips.ensure('a', female: false);
    await store().ensure('a', female: false);
    expect(await file('clips/a-male.bin').readAsBytes(), content['clips/a-male.bin']);
    expect(requests, {'catalog.json': 1, 'clips/a-male.bin': 1});
  });

  test('files kept from older movements are fetched again, also those of the same size', () async {
    await store().ensure('a', female: false);
    // What an older app left: no note of where it came from, and a clip as long as the corrected one.
    file('from').deleteSync();
    file('clips/a-male.bin').writeAsBytesSync([9, 9, 9, 9]);
    file('clips/gone-male.bin').writeAsBytesSync([1]);
    requests.clear();

    await store().ensure('a', female: false);
    expect(await file('clips/a-male.bin').readAsBytes(), content['clips/a-male.bin']);
    expect(file('clips/gone-male.bin').existsSync(), isFalse);
    expect(requests, {'catalog.json': 1, 'clips/a-male.bin': 1});

    await store().ensure('a', female: false);
    expect(requests, {'catalog.json': 1, 'clips/a-male.bin': 1}, reason: 'the same movements are kept');
  });

  test('says how many bytes of an exercise have arrived', () async {
    final clips = store();
    expect(clips.progress('a', female: false), (got: 0, total: 7));
    final seen = <int>[];
    clips.received.addListener(() => seen.add(clips.progress('a', female: false).got));
    await clips.ensure('a', female: false);
    expect(seen.last, 7);
    expect(seen, orderedEquals([...seen]..sort()));
    // Files already there count at once.
    final again = store();
    await again.ensure('a', female: false);
    expect(again.progress('a', female: false), (got: 7, total: 7));
    await again.clear();
    expect(again.progress('a', female: false).got, 0);
  });

  test('a download that broke off does not count', () async {
    final clips = store();
    broken = true;
    await expectLater(clips.ensure('a', female: false), throwsA(isA<Exception>()));
    expect(clips.progress('a', female: false).got, 0);
    broken = false;
    await clips.ensure('a', female: false);
    expect(clips.progress('a', female: false), (got: 7, total: 7));
  });

  test('two calls at the same time download each file once', () async {
    final clips = store();
    await Future.wait([clips.ensure('a', female: false), clips.ensure('a', female: false)]);
    expect(requests, {'catalog.json': 1, 'clips/a-male.bin': 1});
  });

  test('a broken download works on retry', () async {
    final clips = store();
    broken = true;
    await expectLater(clips.ensure('a', female: false), throwsA(isA<Exception>()));
    expect(file('catalog.json').existsSync(), isFalse);
    broken = false;
    await clips.ensure('a', female: false);
    expect(await file('catalog.json').readAsBytes(), content['catalog.json']);
  });

  test('a bundled file comes from the app and is checked like a download', () async {
    ClipStore bundled(List<int> inApp) => ClipStore(folder, {
      'base': 'http://localhost:${server.port}/',
      'files': {
        'clips/b-male.bin': {
          'size': 3,
          'sha256': sha256.convert([8, 9, 10]).toString(),
        },
      },
      'bundled': ['clips/b-male.bin'],
      'clips': {
        'b': {
          'male': ['clips/b-male.bin'],
        },
      },
    }, assets: _Assets({'assets/3d/clips/b-male.bin': inApp}));

    await expectLater(bundled([0, 0, 0]).ensure('b', female: false), throwsFormatException);
    expect(file('clips/b-male.bin').existsSync(), isFalse);
    final clips = bundled([8, 9, 10]);
    await clips.ensure('b', female: false);
    expect(await file('clips/b-male.bin').readAsBytes(), [8, 9, 10]);
    expect(clips.progress('b', female: false), (got: 3, total: 3));
    expect(requests, isEmpty);
  });

  test('clear removes the files', () async {
    final clips = store();
    await clips.ensure('a', female: false);
    await clips.clear();
    expect(file('catalog.json').existsSync(), isFalse);
    expect(file('clips/a-male.bin').existsSync(), isFalse);
    await clips.ensure('a', female: false);
    expect(file('clips/a-male.bin').existsSync(), isTrue);
  });
  test('the list is read when first asked for, not when the app starts', () {
    final clips = ClipStore.text(folder, 'not a list');
    expect(() => clips.manifest, throwsFormatException);
    final real = ClipStore.text(folder, '{"base": "https://example.com/", "files": {}, "clips": {"a": {}}}');
    expect(real.manifest['clips'], contains('a'));
  });
}

class _Assets extends CachingAssetBundle {
  _Assets(this.files);

  final Map<String, List<int>> files;

  @override
  Future<ByteData> load(String key) async => ByteData.sublistView(Uint8List.fromList(files[key]!));
}
