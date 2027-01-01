import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:fit_app/library/clip_store.dart';
import 'package:fit_app/library/view_fit.dart';
import 'package:flutter_test/flutter_test.dart';

// The 3D files that ship in the app, taken through the real manifest and the app's own assets into the
// folder the Android player reads.
// android/app/src/test runs the player's classes on the same files.

Object? json(String path) => jsonDecode(File(path).readAsStringSync());

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final manifest = json('assets/manifest.json') as Map<String, dynamic>;
  final bundled = (manifest['bundled'] as List).cast<String>().toSet();
  final ours = {
    for (final MapEntry(:key, :value) in (manifest['clips'] as Map<String, dynamic>).entries)
      if (bundled.contains('clips/$key-male.bin')) key: value as Map<String, dynamic>,
  };

  late HttpServer server;
  late Directory folder;
  late List<String> requests;

  /// A server that has nothing: whatever is asked of it fails, like a phone without a connection.
  ClipStore store() => ClipStore(folder, {...manifest, 'base': 'http://localhost:${server.port}/'});
  File file(String path) => File('${folder.path}/$path');

  setUp(() async {
    HttpOverrides.global = null;
    requests = [];
    server = await HttpServer.bind('localhost', 0);
    server.listen((request) async {
      requests.add(request.uri.path.substring(1));
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
    });
    folder = await Directory.systemTemp.createTemp();
  });
  tearDown(() async {
    await server.close(force: true);
    await folder.delete(recursive: true);
  });

  /// What the player asks of the folder for one movement.
  void expectPlayable(String id, String sex) {
    final catalog = jsonDecode(file('catalog.json').readAsStringSync()) as List;
    final entry = catalog.singleWhere((e) => e['id'] == id) as Map<String, dynamic>;
    expect(entry.keys, containsAll(['name', 'frames', 'fps', 'muscles', 'mistakes']), reason: id);
    final clip = file('clips/$id-$sex.bin').readAsBytesSync();
    expect(ascii.decode(clip.sublist(0, 4)), 'TTF1', reason: id);
    final start = ByteData.sublistView(clip).getUint32(4, Endian.little);
    final header = jsonDecode(utf8.decode(clip.sublist(8, start))) as Map<String, dynamic>;
    final rig = header['rig'] as String;
    expect('${sha256.convert(file('rigs/$rig.bin').readAsBytesSync())}', header['rigHash'], reason: id);
    expect(file('rigs/$rig.json').existsSync(), isTrue);
    expect(file('skins/$sex.jpg').existsSync(), isTrue);
    final gear = [
      ?header['stationary'],
      ?header['prop'],
      ...?header['rigid'] as List?,
      for (final piece in header['pieces'] as List? ?? []) (piece as List).first,
    ];
    for (final name in gear) {
      expect(file('equipment/$name.bin').existsSync() && file('equipment/$name.json').existsSync(), isTrue);
    }
    // The app's own framing reads the same files. It has nothing to measure without a wall, mat or machine.
    if (gear.isNotEmpty) expect(viewFit(folder, id, female: sex == 'female', ratio: 1), isNotNull, reason: id);
  }

  test('a phone that was never online plays every bundled movement', () async {
    expect(ours, hasLength(10));
    for (final id in ours.keys) {
      for (final sex in ['male', 'female']) {
        await store().ensure(id, female: sex == 'female');
        expectPlayable(id, sex);
      }
    }
    expect(requests, isEmpty);
  });

  test('an update replaces the downloaded catalogue and keeps the other files', () async {
    // The catalogue as downloaded before: the source's alone, without ours.
    final all = json('assets/3d/catalog.json') as List;
    final old = all.where((e) => !ours.containsKey(e['id'])).toList();
    expect(old, hasLength(685));
    file('from').writeAsStringSync('http://localhost:${server.port}/');
    file('catalog.json').writeAsStringSync(jsonEncode(old));
    const rig = 'rigs/body-palm-male.bin';
    file(rig).createSync(recursive: true);
    file(rig).writeAsBytesSync(File('assets/3d/$rig').readAsBytesSync());
    final downloaded = DateTime(2020);
    file(rig).setLastModifiedSync(downloaded);

    await store().ensure('childs-pose', female: false);
    expectPlayable('childs-pose', 'male');
    expect(file(rig).lastModifiedSync(), downloaded);
    expect(requests, isEmpty);
  });

  test('a file that ships in the app is not downloaded for any other exercise', () async {
    final clips = manifest['clips'] as Map<String, dynamic>;
    final shared = <String>{};
    for (final MapEntry(:key, :value) in clips.entries) {
      if (ours.containsKey(key)) continue;
      shared.addAll((value['male'] as List).cast<String>().where(bundled.contains));
    }
    expect(shared, containsAll(['catalog.json', 'rigs/body-palm-male.bin', 'skins/male.jpg']));

    // One of the source's that uses a body and a machine which ship in the app.
    const id = 'incline-treadmill-walk';
    final paths = (clips[id]['male'] as List).cast<String>();
    expect(paths.where(bundled.contains), contains('rigs/body-palm-male.bin'));
    await expectLater(store().ensure(id, female: false), throwsA(isA<HttpException>()));
    // The others of the same exercise still arrive after the first one failed.
    for (var i = 0; i < 50 && paths.where(bundled.contains).any((p) => !file(p).existsSync()); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(requests.toSet(), paths.toSet().difference(bundled));
  });
}
