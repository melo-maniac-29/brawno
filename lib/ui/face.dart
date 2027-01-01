/// The avatar: flat shapes with closed eyes, put together from the grey parts in assets/face (tool/faces). It is
/// kept as `a1` and one letter for each of eleven choices, which is all that is ever sent.
library;

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// The eleven choices, in the order of their letters. The lists only ever grow at the end: a letter stands for
/// its place, on every phone that reads it.
enum FacePart {
  shape(['Narrow', 'Broad']),
  skin([
    'very light',
    'light',
    'light warm',
    'tan',
    'medium',
    'medium brown',
    'brown',
    'deep brown',
    'dark brown',
    'very dark',
  ]),
  hair([
    'Short',
    'Buzz cut',
    'Fade',
    'Side parting',
    'Receding',
    'Thin on top',
    'Curls',
    'Afro',
    'Cornrows',
    'Locs',
    'Braids',
    'Bob',
    'Long',
    'Waves',
    'Ponytail',
    'Bun',
    'Two puffs',
    'Top knot',
    'No hair',
  ]),
  hairColour(['black', 'dark brown', 'light brown', 'auburn', 'blond', 'grey', 'white', 'red']),
  beard(['No beard', 'Stubble', 'Short beard', 'Full beard', 'Goatee', 'Moustache']),
  glasses(['No glasses', 'Round', 'Square']),
  covering(['Nothing', 'Hijab', 'Turban', 'Cap', 'Beanie', 'Kippah', 'Headband']),
  coveringColour(_clothNames),
  top(['T-shirt', 'Vest']),
  topColour(_clothNames),
  aid(['No hearing aid', 'Hearing aid']);

  const FacePart(this.names);

  /// What each choice is called, a colour by its colour.
  final List<String> names;

  /// The colours of a part that is a colour.
  List<Color>? get colours => switch (this) {
    skin => _skins,
    hairColour => _hairs,
    coveringColour || topColour => _cloths,
    _ => null,
  };
}

const _clothNames = ['red', 'charcoal', 'white', 'mustard', 'green', 'navy', 'orange', 'plum'];

const _skins = [
  Color(0xffecc9b4),
  Color(0xffe6b898),
  Color(0xffe0ab84),
  Color(0xffd29c73),
  Color(0xffbb835b),
  Color(0xffa26c46),
  Color(0xff8a5638),
  Color(0xff744831),
  Color(0xff603b2a),
  Color(0xff4e3125),
];
const _hairs = [
  Color(0xff1b1716),
  Color(0xff4a2d1e),
  Color(0xffa8763f),
  Color(0xff7a3a20),
  Color(0xffd2a75e),
  Color(0xff8e8e8c),
  Color(0xffd8d7d3),
  Color(0xffb3262b),
];
const _cloths = [
  Color(0xffe02a30),
  Color(0xff2b3035),
  Color(0xfff0efeb),
  Color(0xffc9a13b),
  Color(0xff3a5a46),
  Color(0xff3a4a5c),
  Color(0xffc9562b),
  Color(0xff6a4a63),
];

/// The file names of the choices that are drawn, by their place; null draws nothing.
const _hairFiles = [
  'short',
  'buzz',
  'fade',
  'side',
  'receding',
  'ring',
  'curls',
  'afro',
  'cornrows',
  'locs',
  'braids',
  'bob',
  'long',
  'waves',
  'pony',
  'bun',
  'puffs',
  'top',
  null,
];
const _beardFiles = [null, 'stubble', 'short', 'full', 'goatee', 'tash'];
const _glassesFiles = [null, 'round', 'square'];
const _coveringFiles = [null, 'hijab', 'turban', 'cap', 'beanie', 'kippah', 'band'];

/// A little lighter than the colour itself, as two flat tones look darker than the lit figure did.
Color _lift(Color c, double white, [double times = 1.16]) {
  double one(double v) => (v * times + (1 - v) * white).clamp(0, 1);
  return Color.from(alpha: 1, red: one(c.r), green: one(c.g), blue: one(c.b));
}

/// One picture of the face in its colour; without [asset] the closed eyes and the mouth.
typedef FaceLayer = ({String? asset, Color colour});

@immutable
class Face {
  /// Every choice the first one.
  const Face() : _picks = const [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
  const Face._(this._picks);

  /// A code from anywhere. A letter that is not known, or missing, is the first choice.
  factory Face.parse(String code) => Face._([
    for (final part in FacePart.values)
      switch (code.startsWith('a1') && code.length > part.index + 2 ? code.codeUnitAt(part.index + 2) - 0x61 : 0) {
        final i when i >= 0 && i < part.names.length => i,
        _ => 0,
      },
  ]);

  final List<int> _picks;

  int of(FacePart part) => _picks[part.index];

  Face pick(FacePart part, int choice) => Face._([..._picks]..[part.index] = choice);

  String get code => 'a1${String.fromCharCodes([for (final i in _picks) 0x61 + i])}';

  /// From the bottom up.
  List<FaceLayer> get layers {
    final shape = 'ab'[of(FacePart.shape)];
    FaceLayer part(String name, Color colour) => (asset: 'assets/face/$shape-$name.webp', colour: colour);
    final skin = _skins[of(FacePart.skin)];
    final hairColour = _lift(_hairs[of(FacePart.hairColour)], 0.12);
    final covering = _coveringFiles[of(FacePart.covering)];
    final hijab = covering == 'hijab';
    final glasses = switch (_glassesFiles[of(FacePart.glasses)]) {
      final name? => part(name, const Color(0xff4a4d50)),
      null => null,
    };
    // The darkest two skins take darker lines, or the eyes are lost.
    final line = of(FacePart.skin) >= 8 ? 0.2 : 0.32;
    return [
      part('skin', _lift(skin, 0, 1.1)),
      part(const ['tee', 'tank'][of(FacePart.top)], _lift(_cloths[of(FacePart.topColour)], 0.08)),
      if (of(FacePart.aid) == 1) part('aid', const Color(0xffd9d4ca)),
      (asset: null, colour: Color.from(alpha: 1, red: skin.r * line, green: skin.g * line, blue: skin.b * line)),
      if (_beardFiles[of(FacePart.beard)] case final beard?) part('b-$beard', hairColour),
      if (!hijab) ?glasses,
      if (covering == null || covering == 'kippah' || covering == 'band')
        if (_hairFiles[of(FacePart.hair)] case final hair?) part('h-$hair', hairColour),
      if (covering != null) part('c-$covering', _lift(_cloths[of(FacePart.coveringColour)], 0.08)),
      if (hijab) ?glasses,
    ];
  }

  @override
  bool operator ==(Object other) => other is Face && other.code == code;

  @override
  int get hashCode => code.hashCode;
}

/// The face of someone who has not drawn one, worked out from the account's id, so that it is the same on every
/// phone with nothing asked or kept. Warm clothes only; nothing that says something of a person (a covering, a
/// hearing aid, thin hair) is guessed.
String readyFace(String id) {
  // FNV-1a: unlike [Object.hashCode] the same everywhere and for good.
  var seed = 0x811c9dc5;
  for (final unit in id.codeUnits) {
    seed = ((seed ^ unit) * 0x01000193) & 0xffffffff;
  }
  int next(int below) {
    seed = (seed * 1664525 + 1013904223) & 0xffffffff;
    return (seed >> 16) % below;
  }

  var face = const Face();
  void pick(FacePart part, int choice) => face = face.pick(part, choice);
  pick(FacePart.shape, next(2));
  pick(FacePart.skin, next(FacePart.skin.names.length));
  pick(FacePart.hair, const [0, 1, 2, 3, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15][next(14)]);
  // Black to blond.
  pick(FacePart.hairColour, next(5));
  if (next(5) == 0) pick(FacePart.beard, 1 + next(3));
  if (next(6) == 0) pick(FacePart.glasses, 1 + next(2));
  pick(FacePart.top, next(2));
  // Red, mustard, orange.
  pick(FacePart.topColour, const [0, 3, 6][next(3)]);
  return face.code;
}

/// The picture of the account [id] at [size]: the face they drew, or their ready one. Never letters.
Widget pictureOf(String avatar, String id, double size) =>
    FacePicture(avatar.isEmpty ? readyFace(id) : avatar, size: size);

/// The square picture of a code. The name beside it says who it is, so it is not read aloud.
class FacePicture extends StatelessWidget {
  const FacePicture(this.code, {super.key, required this.size});
  final String code;
  final double size;

  /// The parts are this many pixels square.
  static const _pixels = 302;

  @override
  Widget build(BuildContext context) {
    final wide = (size * MediaQuery.devicePixelRatioOf(context)).round().clamp(1, _pixels);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: (Theme.of(context).extension<AppColors>() ?? AppColors.light).up,
          shape: BoxShape.circle,
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            for (final layer in Face.parse(code).layers)
              if (layer.asset case final asset?)
                Image.asset(
                  asset,
                  color: layer.colour,
                  colorBlendMode: BlendMode.modulate,
                  cacheWidth: wide,
                  filterQuality: FilterQuality.medium,
                  gaplessPlayback: true,
                )
              else
                CustomPaint(painter: _Lines(layer.colour)),
          ],
        ),
      ),
    );
  }
}

/// The closed eyes and the mouth, as curves on the 384 square the parts were lit on, of which they are cut out.
class _Lines extends CustomPainter {
  const _Lines(this.colour);
  final Color colour;

  static const _curves = [
    [123.0, 154.0, 132.0, 163.0, 142.0, 154.0],
    [173.0, 154.0, 184.0, 163.0, 196.0, 154.0],
    [140.0, 205.0, 152.0, 213.0, 167.0, 204.0],
  ];

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..scale(size.width / FacePicture._pixels)
      ..translate(-46, -14);
    final pen = Paint()
      ..color = colour
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 4.6;
    for (final [x, y, cx, cy, ex, ey] in _curves) {
      canvas.drawPath(
        Path()
          ..moveTo(x, y)
          ..quadraticBezierTo(cx, cy, ex, ey),
        pen,
      );
    }
  }

  @override
  bool shouldRepaint(_Lines old) => old.colour != colour;
}
