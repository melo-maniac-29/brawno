/// Where the 3D camera has to stand so that all of an exercise is in the picture.
///
/// The files frame each movement by hand, and for many large machines too
/// closely. The player only offers that framing, so this measures what will be
/// drawn and says how to move away from it.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// The point to look at, and how much smaller to draw than the files say.
typedef CameraFit = ({double x, double y, double z, double zoom});

/// [box] holds everything measured, as min x, y, z and max x, y, z: the player
/// must keep it in the picture while it turns. [camera] is null when the
/// opening view of the files needs no change.
typedef ViewFit = ({CameraFit? camera, List<double> box});

/// The player's camera sees six degrees.
final _slope = tan(pi / 60);

/// How much of half the picture the exercise may take once it has been moved.
const _room = 0.96;

/// How long one round of the movement lasts and how many pictures a second it has, or null
/// when the catalogue in [folder] does not say.
({Duration round, int fps})? movementLength(Directory folder, String exerciseId) {
  try {
    final catalog = jsonDecode(File('${folder.path}/catalog.json').readAsStringSync()) as List;
    final entry = catalog.cast<Map<String, dynamic>>().firstWhere((e) => e['id'] == exerciseId);
    final fps = (entry['fps'] as num).toInt();
    return (round: Duration(microseconds: (entry['frames'] as num) * 1000000 ~/ fps), fps: fps);
  } on Exception {
    return null;
  } on Error {
    return null;
  }
}

/// Null when the files cannot be read or there is nothing to measure.
/// The files of [exerciseId] must be in [folder]; [ratio] is the height of the picture by its width.
ViewFit? viewFit(Directory folder, String exerciseId, {required bool female, required double ratio}) {
  try {
    final clip = File('${folder.path}/clips/$exerciseId-${female ? 'female' : 'male'}.bin').readAsBytesSync();
    final start = ByteData.sublistView(clip).getUint32(4, Endian.little);
    final header = jsonDecode(utf8.decode(Uint8List.sublistView(clip, 8, start))) as Map<String, dynamic>;
    final camera = header['camera'] as Map<String, dynamic>;
    final from = _numbers(camera['from']), center = _numbers(camera['center']);

    final yaw = atan2(from[0], from[2]);
    final pitch = atan2(from[1], sqrt(from[0] * from[0] + from[2] * from[2]));
    final toCamera = [sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)];
    final right = [cos(yaw), 0.0, -sin(yaw)];
    final up = [
      toCamera[1] * right[2] - toCamera[2] * right[1],
      toCamera[2] * right[0] - toCamera[0] * right[2],
      toCamera[0] * right[1] - toCamera[1] * right[0],
    ];
    final height = max((camera['height'] as num).toDouble(), (camera['width'] as num) * ratio);
    final distance = height / (2 * _slope);

    final least = List.filled(3, double.infinity), most = List.filled(3, double.negativeInfinity);
    var left = double.infinity, low = double.infinity;
    var rightmost = double.negativeInfinity, high = double.negativeInfinity;
    void see(double x, double y, double z) {
      for (final (i, n) in [x, y, z].indexed) {
        least[i] = min(least[i], n);
        most[i] = max(most[i], n);
      }
      final p = [x - center[0], y - center[1], z - center[2]];
      double along(List<double> axis) => p[0] * axis[0] + p[1] * axis[1] + p[2] * axis[2];
      final depth = (distance - along(toCamera)) * _slope;
      final across = along(right) * ratio / depth, over = along(up) / depth;
      left = min(left, across);
      rightmost = max(rightmost, across);
      low = min(low, over);
      high = max(high, over);
    }

    _everything(folder, clip, start, header, see);
    if (rightmost < left) return null;
    final box = [...least, ...most];
    if (max(max(-left, rightmost), max(-low, high)) <= 1) return (camera: null, box: box);

    final across = (left + rightmost) / 2, over = (low + high) / 2;
    final half = max(rightmost - left, high - low) / 2;
    double moved(int i) => center[i] + (right[i] * across / ratio + up[i] * over) * distance * _slope;
    return (camera: (x: moved(0), y: moved(1), z: moved(2), zoom: min(1, _room / half)), box: box);
  } on Exception {
    return null;
  } on Error {
    // A file that is not what it says throws range and type errors.
    return null;
  }
}

List<double> _numbers(Object? list) => [for (final n in list as List) (n as num).toDouble()];

/// Calls [see] for every point of the machines, moving parts and cables of a clip.
/// The body itself stays within them, or within the framing of the files.
void _everything(
  Directory folder,
  Uint8List clip,
  int start,
  Map<String, dynamic> header,
  void Function(double x, double y, double z) see,
) {
  Float32List section(String key) {
    final [offset as int, size as int] = header['layout'][key] as List;
    // Copied, as the numbers may not start where a list of them could.
    return Uint8List.fromList(Uint8List.sublistView(clip, start + offset, start + offset + size)).buffer
        .asFloat32List();
  }

  Float32List mesh(String name) {
    final about = jsonDecode(File('${folder.path}/equipment/$name.json').readAsStringSync()) as Map<String, dynamic>;
    final [offset as int, size as int] = about['layout']['positions'] as List;
    final bytes = File('${folder.path}/equipment/$name.bin').readAsBytesSync();
    return Uint8List.fromList(Uint8List.sublistView(bytes, offset, offset + size)).buffer.asFloat32List();
  }

  /// A mesh moved by [at] after being turned by the quaternion [turn].
  void place(Float32List points, List<double> at, List<double> turn) {
    final [x, y, z, w] = turn;
    for (var i = 0; i + 2 < points.length; i += 3) {
      final px = points[i], py = points[i + 1], pz = points[i + 2];
      final tx = 2 * (y * pz - z * py), ty = 2 * (z * px - x * pz), tz = 2 * (x * py - y * px);
      see(
        at[0] + px + w * tx + y * tz - z * ty,
        at[1] + py + w * ty + z * tx - x * tz,
        at[2] + pz + w * tz + x * ty - y * tx,
      );
    }
  }

  const still = [0.0, 0.0, 0.0], upright = [0.0, 0.0, 0.0, 1.0];
  final stationary = header['stationary'] as String?;
  if (stationary != null) place(mesh(stationary), still, upright);
  for (final piece in header['pieces'] as List? ?? const []) {
    final numbers = _numbers((piece as List).sublist(1));
    place(mesh(piece[0] as String), numbers.sublist(0, 3), numbers.sublist(3, 7));
  }
  final rigid = (header['rigid'] as List? ?? const []).cast<String>();
  if (rigid.isNotEmpty) {
    final places = section('goodRigid');
    final meshes = [for (final name in rigid) mesh(name)];
    for (var at = 0; at + 7 <= places.length; at += 7) {
      place(meshes[at ~/ 7 % meshes.length], places.sublist(at, at + 3), places.sublist(at + 3, at + 7));
    }
  }
  // Cylinders and boxes: those that stand still say both ends, the others are in the movement.
  final parts = (header['parts'] as List? ?? const []).cast<List<dynamic>>();
  for (final part in parts) {
    for (var end = 4; end + 3 <= part.length; end += 3) {
      final [x, y, z] = _numbers(part.sublist(end, end + 3));
      see(x, y, z);
    }
  }
  if (parts.any((part) => part.length == 4)) {
    final ends = section('goodParts');
    for (var i = 0; i + 2 < ends.length; i += 3) {
      see(ends[i], ends[i + 1], ends[i + 2]);
    }
  }
}
