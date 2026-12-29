import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:fit_app/library/player_view.dart';
import 'package:fit_app/library/view_fit.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

late Directory folder;

/// Half of the height of the player's picture, one metre away.
final slope = tan(pi / 60);

Uint8List floats(List<double> values) => Float32List.fromList(values).buffer.asUint8List();

void write(String path, List<int> bytes) => File('${folder.path}/$path')
  ..createSync(recursive: true)
  ..writeAsBytesSync(bytes);

void equipment(String name, List<double> positions) {
  final bytes = floats(positions);
  write('equipment/$name.bin', bytes);
  write(
    'equipment/$name.json',
    utf8.encode(
      jsonEncode({
        'layout': {
          'positions': [0, bytes.length],
        },
      }),
    ),
  );
}

/// A camera looking along -z at the point (0, 1, 0), 2 m high and wide.
void clip(Map<String, Object> header, {Map<String, List<double>> sections = const {}}) {
  final payload = <int>[];
  final layout = <String, List<int>>{};
  for (final MapEntry(:key, :value) in sections.entries) {
    layout[key] = [payload.length, value.length * 4];
    payload.addAll(floats(value));
  }
  var head = utf8.encode(
    jsonEncode({
      'camera': {
        'center': [0.0, 1.0, 0.0],
        'from': [0.0, 0.0, 1.0],
        'height': 2.0,
        'width': 2.0,
      },
      'layout': layout,
      ...header,
    }),
  );
  final start = (8 + head.length + 15) ~/ 16 * 16;
  head = Uint8List(start - 8)
    ..fillRange(0, start - 8, 32)
    ..setAll(0, head);
  write('clips/press-male.bin', [
    ...ascii.encode('TTF1'),
    ...(ByteData(4)..setUint32(0, start, Endian.little)).buffer.asUint8List(),
    ...head,
    ...payload,
  ]);
}

ViewFit? fit({double ratio = 1}) => viewFit(folder, 'press', female: false, ratio: ratio);

void main() {
  setUp(() => folder = Directory.systemTemp.createTempSync('fit'));
  tearDown(() => folder.deleteSync(recursive: true));

  test('what is already inside the picture is left as it was framed', () {
    equipment('bench', [-0.8, 0.5, 0, 0.8, 1.5, 0]);
    clip({'stationary': 'bench'});
    expect(fit(), isNull);
  });

  test('a machine wider than the picture moves the camera back until it fits', () {
    equipment('rack', [-2, 1, 0, 2, 1, 0]);
    clip({'stationary': 'rack'});
    final found = fit()!;
    expect(found.zoom, closeTo(0.48, 0.001));
    expect(found.x, closeTo(0, 0.001));
    expect(found.y, closeTo(1, 0.001));
  });

  test('one that sticks out on one side is moved to the middle first', () {
    equipment('sled', [-1.4, 1, 0, 0.4, 1, 0]);
    clip({'stationary': 'sled'});
    final found = fit()!;
    expect(found.x, closeTo(-0.5, 0.001));
    expect(found.zoom, 1, reason: 'it is 1.8 m wide, so moving it is enough');
  });

  test('a picture wider than it is high still shows the height', () {
    equipment('tower', [0, -1, 0, 0, 3, 0]);
    clip({'stationary': 'tower'});
    expect(fit(ratio: 0.5)!.zoom, closeTo(0.48, 0.001));
  });

  test('pieces stand where the clip puts them, turned as it says', () {
    equipment('arm', [0, 1, 0, 2, 1, 0]);
    // Half a turn about the upright axis, then 0.5 m to the side.
    clip({
      'pieces': [
        ['arm', 0.5, 0, 0, 0, 1, 0, 0],
      ],
    });
    expect(fit()!.x, lessThan(-0.4));
  });

  test('moving machine parts and cables count wherever they travel', () {
    equipment('pad', [0, 0, 0]);
    clip(
      {
        'rigid': ['pad'],
        'parts': [
          [0, 0.01, 0.01, 0],
        ],
      },
      sections: {
        'goodRigid': [0, 1, 0, 0, 0, 0, 1, 2, 1, 0, 0, 0, 0, 1],
        'goodParts': [0, 1, 0, 0, 3, 0],
      },
    );
    final found = fit()!;
    expect(found.x, closeTo(1, 0.05));
    expect(found.zoom, lessThan(1));
  });

  test('files that are missing or damaged leave the picture as it was', () {
    expect(fit(), isNull);
    write('clips/press-male.bin', [1, 2, 3]);
    expect(fit(), isNull);
    clip({'stationary': 'gone'});
    expect(fit(), isNull);
  });

  test('a camera seen from a side fits along that side', () {
    equipment('long', [0, 1, -2, 0, 1, 2]);
    clip({
      'stationary': 'long',
      'camera': {
        'center': [0.0, 1.0, 0.0],
        'from': [1.0, 0.0, 0.0],
        'height': 2.0,
        'width': 2.0,
      },
    });
    expect(fit()!.zoom, closeTo(0.48, 0.001));
    expect(slope, greaterThan(0));
  });

  testWidgets('the player is moved before the exercise is called ready', (tester) async {
    equipment('rack', [-2, 1, 0, 2, 1, 0]);
    clip({'stationary': 'rack'});
    final heard = <Object>[];
    int? id;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, (call) async {
      if (call.method != 'create') return null;
      id = (call.arguments as Map)['id'] as int;
      messenger.setMockMethodCallHandler(MethodChannel('player/$id'), (call) async {
        if (call.method == 'fit') heard.add((call.arguments as Map)['zoom'] as Object);
        return null;
      });
      return 1;
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 300,
            height: 300,
            child: PlayerView(
              folder: folder.path,
              exercise: 'press',
              dark: true,
              female: false,
              onReady: () => heard.add('ready'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => messenger.handlePlatformMessage(
        'player/$id',
        const StandardMethodCodec().encodeMethodCall(const MethodCall('ready')),
        (_) {},
      ),
    );
    await tester.pumpAndSettle();
    expect(heard, [closeTo(0.48, 0.001), 'ready']);
  });
}
