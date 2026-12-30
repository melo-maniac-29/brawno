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

/// How far the farthest of [points] is from the middle of a square picture, after the player has turned
/// [degrees]. More than 1 is outside. This is the maths of the player's Camera.place.
double turned(List<List<double>> points, ViewFit found, List<List<double>> bounds, double degrees) {
  final yaw = degrees * pi / 180;
  final direction = [sin(yaw), 0.0, cos(yaw)], right = [cos(yaw), 0.0, -sin(yaw)], up = [0.0, 1.0, 0.0];
  final e = min(1.0, 3 * sin(yaw / 2).abs()), turn = e * e * (3 - 2 * e);
  double extent(List<double> axis) =>
      [for (var i = 0; i < 3; i++) axis[i].abs() * (bounds[1][i] - bounds[0][i])].reduce((a, b) => a + b);
  final view = found.camera;
  final from = view == null ? [0.0, 1.0, 0.0] : [view.x, view.y, view.z];
  final target = [for (var i = 0; i < 3; i++) from[i] + ((bounds[0][i] + bounds[1][i]) / 2 - from[i]) * turn];
  final height = 2 + max(0.0, max(extent(right), extent(up)) + 0.18 - 2) * turn;
  final distance = height / (2 * slope * (view?.zoom ?? 1));
  var worst = 0.0;
  for (final point in points) {
    final q = [for (var i = 0; i < 3; i++) point[i] - target[i]];
    double along(List<double> axis) => q[0] * axis[0] + q[1] * axis[1] + q[2] * axis[2];
    final depth = (distance - along(direction)) * slope;
    worst = max(worst, max(along(right).abs(), along(up).abs()) / depth);
  }
  return worst;
}

/// What the player is told to keep in the picture: its own bounds, grown to the box.
List<List<double>> grown(List<List<double>> bounds, List<double> box) => [
  [for (var i = 0; i < 3; i++) min(bounds[0][i], box[i])],
  [for (var i = 0; i < 3; i++) max(bounds[1][i], box[i + 3])],
];

void main() {
  setUp(() => folder = Directory.systemTemp.createTempSync('fit'));
  tearDown(() => folder.deleteSync(recursive: true));

  test('what is already inside the picture is left as it was framed, but its box is still told', () {
    equipment('bench', [-0.8, 0.5, -0.1, 0.8, 1.5, 0.2]);
    clip({'stationary': 'bench'});
    final found = fit()!;
    expect(found.camera, isNull);
    expect(found.box, [
      for (final n in [-0.8, 0.5, -0.1, 0.8, 1.5, 0.2]) closeTo(n, 1e-6),
    ]);
  });

  test('the box holds the machine that stands, its pieces, moving rigid parts and cables', () {
    equipment('frame', [-3, 0, 0]);
    equipment('arm', [0, 0, 0]);
    equipment('pad', [0, 0, 0]);
    clip(
      {
        'stationary': 'frame',
        'pieces': [
          ['arm', 0, 4, 0, 0, 0, 0, 1],
        ],
        'rigid': ['pad'],
        'parts': [
          [0, 0.01, 0.01, 0],
          [0, 0.01, 0.01, 0, 0, -2, 0, 0, 0, -5],
        ],
      },
      sections: {
        'goodRigid': [5, 1, 0, 0, 0, 0, 1],
        'goodParts': [0, 1, 0, 0, 1, 6],
      },
    );
    expect(fit()!.box, [-3, -2, -5, 5, 4, 6]);
  });

  test('a wide machine stays in the picture while the player turns', () {
    const points = [
      [-1.0, 1.0, 0.0],
      [3.0, 1.0, 0.0],
    ];
    equipment('rack', [for (final p in points) ...p]);
    clip({'stationary': 'rack'});
    final found = fit()!;
    // The files' own bounds hold the body only.
    const body = [
      [-0.3, 0.0, -0.3],
      [0.3, 1.8, 0.3],
    ];
    final turns = [for (var degrees = 0.0; degrees < 360; degrees += 5) degrees];
    expect(turns.map((d) => turned(points, found, body, d)).reduce(max), greaterThan(1));
    for (final degrees in turns) {
      expect(turned(points, found, grown(body, found.box), degrees), lessThanOrEqualTo(1), reason: '$degrees');
    }
  });

  test('a machine wider than the picture moves the camera back until it fits', () {
    equipment('rack', [-2, 1, 0, 2, 1, 0]);
    clip({'stationary': 'rack'});
    final found = fit()!.camera!;
    expect(found.zoom, closeTo(0.48, 0.001));
    expect(found.x, closeTo(0, 0.001));
    expect(found.y, closeTo(1, 0.001));
  });

  test('one that sticks out on one side is moved to the middle first', () {
    equipment('sled', [-1.4, 1, 0, 0.4, 1, 0]);
    clip({'stationary': 'sled'});
    final found = fit()!.camera!;
    expect(found.x, closeTo(-0.5, 0.001));
    expect(found.zoom, 1, reason: 'it is 1.8 m wide, so moving it is enough');
  });

  test('a picture wider than it is high still shows the height', () {
    equipment('tower', [0, -1, 0, 0, 3, 0]);
    clip({'stationary': 'tower'});
    expect(fit(ratio: 0.5)!.camera!.zoom, closeTo(0.48, 0.001));
  });

  test('pieces stand where the clip puts them, turned as it says', () {
    equipment('arm', [0, 1, 0, 2, 1, 0]);
    // Half a turn about the upright axis, then 0.5 m to the side.
    clip({
      'pieces': [
        ['arm', 0.5, 0, 0, 0, 1, 0, 0],
      ],
    });
    expect(fit()!.camera!.x, lessThan(-0.4));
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
    final found = fit()!.camera!;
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
    expect(fit()!.camera!.zoom, closeTo(0.48, 0.001));
    expect(slope, greaterThan(0));
  });

  for (final (name, width, zoom) in [('moved', 2.0, closeTo(0.48, 0.001)), ('left where it is', 0.8, isNull)]) {
    testWidgets('the player is $name and told the box before the exercise is called ready', (tester) async {
      equipment('rack', [-width, 1, 0, width, 1, 0]);
      clip({'stationary': 'rack'});
      final heard = <Object?>[];
      int? id;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, (call) async {
        if (call.method != 'create') return null;
        id = (call.arguments as Map)['id'] as int;
        messenger.setMockMethodCallHandler(MethodChannel('player/$id'), (call) async {
          if (call.method == 'fit') {
            final sent = call.arguments as Map;
            heard.addAll([sent['zoom'], (sent['box'] as List).length]);
          }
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
      expect(heard, [zoom, 6, 'ready']);
    });
  }

  for (final onlyOnTap in [false, true]) {
    final name = onlyOnTap ? 'waits for a tap when asked to' : 'moves three times, then stands still until tapped';
    testWidgets('the player $name', (tester) async {
      clip({});
      // One round lasts a second.
      write(
        'catalog.json',
        utf8.encode(
          jsonEncode([
            {'id': 'press', 'frames': 30, 'fps': 30},
          ]),
        ),
      );
      var playing = true;
      int? id;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, (call) async {
        if (call.method != 'create') return null;
        final made = call.arguments as Map;
        id = made['id'] as int;
        final params = made['params'] as Uint8List;
        playing =
            !((const StandardMessageCodec().decodeMessage(ByteData.sublistView(params)) as Map)['paused'] as bool);
        messenger.setMockMethodCallHandler(MethodChannel('player/$id'), (call) async {
          if (call.method == 'paused') playing = !(call.arguments as bool);
          return null;
        });
        return 1;
      });
      var ready = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox.square(
              dimension: 300,
              child: PlayerView(
                folder: folder.path,
                exercise: 'press',
                dark: true,
                female: false,
                onlyOnTap: onlyOnTap,
                onReady: () => ready = true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await messenger.handlePlatformMessage(
          'player/$id',
          const StandardMethodCodec().encodeMethodCall(const MethodCall('ready')),
          (_) {},
        );
        // The files are read away from the screen.
        for (var i = 0; i < 200 && !ready; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });
      await tester.pump();
      expect(playing, !onlyOnTap);
      if (!onlyOnTap) {
        await tester.pump(const Duration(milliseconds: 2500));
        expect(playing, isTrue);
        await tester.pump(const Duration(seconds: 1));
        expect(playing, isFalse);
      }
      // A drag turns the figure and starts nothing.
      await tester.drag(find.byType(PlayerView), const Offset(60, 0), warnIfMissed: false);
      await tester.pump();
      expect(playing, isFalse);
      await tester.tap(find.byType(PlayerView), warnIfMissed: false);
      await tester.pump();
      expect(playing, isTrue);
      await tester.pump(const Duration(seconds: 4));
      expect(playing, isFalse);
    });
  }
}
