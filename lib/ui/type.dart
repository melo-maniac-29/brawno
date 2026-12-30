/// The sizes of letters of the design, and large leaning words that begin on the margin.
library;

import 'dart:math';

import 'package:material_ui/material_ui.dart';

/// The names of the sizes are those of the spec. None has a colour, so each takes the one around it.
abstract final class AppType {
  static const _base = TextStyle(
    fontFamily: 'HankenGrotesk',
    fontFeatures: [FontFeature.tabularFigures()],
    letterSpacing: 0,
    height: 1.4,
    // Above and below a line alike, as in the frames.
    leadingDistribution: TextLeadingDistribution.even,
    fontWeight: FontWeight.w400,
    fontStyle: FontStyle.normal,
  );

  static TextStyle _lean(double size, {double spacing = -0.035, double height = 0.96}) => _base.copyWith(
    fontSize: size,
    fontWeight: FontWeight.w800,
    fontStyle: FontStyle.italic,
    letterSpacing: size * spacing,
    height: height,
  );

  /// Rest and holding, and "Rest" and "Done" on Today.
  static final time = _lean(128, spacing: -0.03, height: 0.95), word = _lean(104);

  /// The name of a workout, of an exercise, what comes next, and the title of a sheet.
  static final day = _lean(68), exercise = _lean(36), next = _lean(32), sheet = _lean(30);

  /// A page's title and a question; and the first screen's words, whose size the page sets.
  static final question = _lean(46, height: 1), welcome = _lean(48, height: 0.94);

  /// Weight, reps or time, smaller the more [characters] it has. [large] is for large text.
  static TextStyle number(int characters, {bool large = false}) => _lean(
    switch (characters) {
      >= 6 => 52,
      >= 4 => large ? 64 : 66,
      _ => large ? 72 : 96,
    },
    spacing: -0.05,
    height: 0.9,
  );

  /// A sentence that matters, rows, everything else, and the line under a row.
  static final say = _base.copyWith(fontSize: 20),
      list = _base.copyWith(fontSize: 17, height: 1.25),
      text = _base.copyWith(fontSize: 16),
      small = _base.copyWith(fontSize: 14);

  /// A weight between two of the font's own, for buttons.
  static TextStyle weight(double weight, double size) => _base.copyWith(
    fontSize: size,
    fontWeight: FontWeight.values[(weight ~/ 100) - 1],
    fontVariations: [FontVariation('wght', weight)],
  );
}

/// How far a glyph begins to the right of its box, as a part of the size. Measured at weight 800.
const _bearing = {
  '0': 0.039, '1': 0.121, '2': 0.003, '3': 0.005, '4': -0.006, //
  '5': 0.014, '6': 0.017, '7': 0.045, '8': 0.008, '9': 0.049,
};

/// Large leaning words, moved left so that their ink begins where all other words do. They grow
/// with the phone's text size by a fifth at most, and get smaller rather than break inside a word.
class Lean extends StatelessWidget {
  const Lean(this.text, this.style, {super.key, this.header = false, this.semanticsLabel, this.fixed = false});
  final String text;
  final TextStyle style;
  final bool header;
  final String? semanticsLabel;

  /// As large as it is, whatever the phone's text size: for words already as large as fits.
  final bool fixed;

  static const _grows = 1.2, _smallest = 28.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scaler = fixed ? TextScaler.noScaling : MediaQuery.textScalerOf(context).clamp(maxScaleFactor: _grows);
      final spacing = style.letterSpacing! / style.fontSize!;
      final merged = DefaultTextStyle.of(context).style.merge(style);
      // The phone's text size does not reach the spacing, so it is scaled here.
      TextStyle at(double size) => merged.copyWith(fontSize: size, letterSpacing: scaler.scale(size) * spacing);
      var size = style.fontSize!;
      // "Full body 1" and "3 days": the number stays with its word.
      final shown = text.replaceFirst(RegExp(r' (?=\d{1,2}$)|(?<=\d) (?=(days|min)\b)'), '\u00a0');
      if (constraints.hasBoundedWidth) {
        final words = shown.split(RegExp(r'[ \n]'));
        bool fits(double size) => words.every((word) {
          final painter = TextPainter(
            text: TextSpan(text: word, style: at(size)),
            textDirection: TextDirection.ltr,
            textScaler: scaler,
          )..layout();
          final width = painter.width;
          painter.dispose();
          return width <= constraints.maxWidth;
        });
        while (size > _smallest && !fits(size)) {
          size = max(_smallest, size - 2);
        }
      }
      final words = Text(
        shown,
        style: at(size),
        textScaler: scaler,
        softWrap: !fixed,
        overflow: fixed ? TextOverflow.visible : null,
        semanticsLabel: semanticsLabel ?? (shown == text ? null : text),
      );
      // Flutter puts half of the letter spacing before the first letter as well, which is taken back.
      final bearing = _bearing[text.isEmpty ? '' : text[0]] ?? 0.028;
      return Transform.translate(
        offset: Offset(-(bearing + spacing / 2) * scaler.scale(size), 0),
        child: header ? Semantics(header: true, child: words) : words,
      );
    },
  );
}
