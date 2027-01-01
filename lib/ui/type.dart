/// The sizes of letters of the design, and large words.
///
/// Geist only. Headings 600, rows 500, sentences 400, never smaller than 15; tab words 12.
/// [Headline] is a large heading whose ink lines up with the text under it.
library;

import 'dart:math';

import 'package:material_ui/material_ui.dart';

/// The names of the sizes are those of the spec. None has a colour, so each takes the one around it.
abstract final class AppType {
  static const _base = TextStyle(
    fontFamily: 'Geist',
    fontFeatures: [FontFeature.tabularFigures()],
    letterSpacing: 0,
    height: 1.4,
    // Above and below a line alike, as in the frames.
    leadingDistribution: TextLeadingDistribution.even,
    fontWeight: FontWeight.w400,
    fontStyle: FontStyle.normal,
  );

  /// Headings and big numbers, set close.
  static TextStyle _head(double size, double line, {double spacing = -0.024, double weight = 600}) => _base.copyWith(
    fontSize: size,
    fontWeight: FontWeight.values[(weight ~/ 100) - 1],
    fontVariations: [FontVariation('wght', weight)],
    letterSpacing: size * spacing,
    height: line / size,
  );

  /// Rest and holding.
  static final time = _head(132, 124, spacing: -0.055, weight: 300);

  /// A figure that is the point of its page, as a count of workouts.
  static final count = _head(88, 80, spacing: -0.05, weight: 500);

  /// The name of a day, of a page or a person, what comes next, and the title of a sheet.
  static final day = _head(40, 44, spacing: -0.028),
      exercise = _head(34, 38),
      next = _head(28, 34),
      sheet = _head(20, 26, spacing: -0.012);

  /// A page's title and a question; and the first screen's words, whose size the page sets.
  static final question = _head(34, 38), welcome = _head(40, 44, spacing: -0.028);

  /// The name of a part of a page.
  static final part = _head(20, 26, spacing: -0.012);

  /// Weight, reps or time, smaller the more [characters] it has. [large] is for large text.
  static TextStyle number(int characters, {bool large = false}) => _head(
    switch (characters) {
      >= 6 => 44,
      >= 4 => 52,
      _ => 64,
    },
    68,
    spacing: -0.04,
    weight: 500,
  );

  /// A sentence that matters, rows, everything else, and the line under a row.
  static final say = _base.copyWith(fontSize: 17, height: 24 / 17, letterSpacing: -0.1),
      list = _base.copyWith(
        fontSize: 17,
        height: 24 / 17,
        letterSpacing: -0.1,
        fontWeight: FontWeight.w500,
        fontVariations: const [FontVariation('wght', 500)],
      ),
      text = _base.copyWith(fontSize: 17, height: 24 / 17, letterSpacing: -0.1),
      small = _base.copyWith(fontSize: 15, height: 21 / 15);

  /// A weight between two of the font's own, for buttons.
  static TextStyle weight(double weight, double size) => _base.copyWith(
    fontSize: size,
    fontWeight: FontWeight.values[(weight ~/ 100) - 1],
    fontVariations: [FontVariation('wght', weight)],
  );
}

/// How far a glyph begins to the right of its box, as a part of the size. Measured at weight 600.
const _bearing = {
  // Digits are the tabular ones, as every size has them.
  '0': 0.038,
  '1': 0.093,
  '2': 0.050,
  '3': 0.042,
  '4': 0.028,
  '5': 0.044,
  '6': 0.046,
  '7': 0.052,
  '8': 0.030,
  '9': 0.046,
  'A': 0.019,
  'B': 0.080,
  'C': 0.043,
  'D': 0.080,
  'E': 0.080,
  'F': 0.080,
  'G': 0.043,
  'H': 0.080,
  'I': 0.080,
  'J': 0.055,
  'K': 0.080,
  'L': 0.080,
  'M': 0.080,
  'N': 0.080,
  'O': 0.043,
  'P': 0.080,
  'Q': 0.043,
  'R': 0.080,
  'S': 0.053,
  'T': 0.011,
  'U': 0.065,
  'V': 0.019,
  'W': 0.037,
  'Y': -0.007,
};

/// Large words, moved left so that their ink begins on the margin. They grow with the phone's text size by a fifth at most, and get smaller rather than break inside a word.
class Headline extends StatelessWidget {
  const Headline(this.text, this.style, {super.key, this.header = false, this.semanticsLabel, this.fixed = false});
  final String text;
  final TextStyle style;
  final bool header;
  final String? semanticsLabel;

  /// As large as it is, whatever the phone's text size: for words already as large as fits.
  final bool fixed;

  /// The first letter of the text under a heading stands this far in from the margin.
  static const _grows = 1.2, _smallest = 24.0, _inset = 1.5;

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
      // The light "1" of a clock stands further in than the bold one.
      final light = text.startsWith('1') && style.fontWeight == FontWeight.w300;
      final bearing = light ? 0.108 : _bearing[text.isEmpty ? '' : text[0]] ?? 0.05;
      return Transform.translate(
        offset: Offset(_inset - (bearing + spacing / 2) * scaler.scale(size), 0),
        child: header ? Semantics(header: true, child: words) : words,
      );
    },
  );
}
