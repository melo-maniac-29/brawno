/// The sizes of letters of the design, and large words.
///
/// Bricolage Grotesque in two cuts: the words (400 to 800), and a narrow heavy one for names and figures,
/// which is what one remembers. Never smaller than 15; tab words 12.
/// [Headline] is a large heading whose ink lines up with the text under it.
library;

import 'dart:math';

import 'package:material_ui/material_ui.dart';

/// The names of the sizes are those of the spec. None has a colour, so each takes the one around it.
abstract final class AppType {
  /// The family of the words, and the narrow heavy cut of names and figures.
  static const words = 'Bricolage', tight = 'Bricolage Tight';

  static const _base = TextStyle(
    fontFamily: words,
    fontFeatures: [FontFeature.tabularFigures()],
    letterSpacing: 0,
    height: 1.4,
    // Above and below a line alike, as in the frames.
    leadingDistribution: TextLeadingDistribution.even,
    fontWeight: FontWeight.w400,
    fontVariations: [FontVariation('wght', 400)],
    fontStyle: FontStyle.normal,
  );

  /// Names and big figures: narrow and heavy. The letters are not set closer than drawn: each stands by
  /// itself, at every size.
  static TextStyle _head(double size, double line, {double spacing = 0.02}) => _base.copyWith(
    fontFamily: tight,
    fontSize: size,
    fontWeight: FontWeight.w800,
    fontVariations: const [],
    letterSpacing: size * spacing,
    height: line / size,
  );

  /// Rest and holding.
  static final time = _head(200, 160);

  /// The figure a page is about, as a count of workouts: [figure] at the size of the profile.
  static final count = figure(208);

  /// A figure at [size], its line as high as its digits.
  static TextStyle figure(double size) => _head(size, size * 0.78);

  /// The name of a day, of a page or a person, what comes next, and the title of a sheet.
  static final day = _head(62, 56),
      exercise = _head(40, 42),
      next = _head(32, 34),
      sheet = weight(800, 20).copyWith(height: 26 / 20, letterSpacing: -0.2);

  /// A page's title and a question; and the first screen's words, whose size the page sets.
  static final question = _head(40, 42), welcome = _head(62, 56);

  /// The word on the band, and on the tall one of a set.
  static final band = _head(46, 46), bandTall = _head(92, 84);

  /// The name of a part of a page.
  static final part = sheet;

  /// Weight, reps or time, smaller the more [characters] it has. [large] is for large text.
  static TextStyle number(int characters, {bool large = false}) => figure(switch (characters) {
    >= 6 => 64,
    >= 5 => 84,
    >= 4 => 100,
    _ => 124,
  });

  /// A sentence that matters, rows, everything else, and the line under a row.
  static final say = _base.copyWith(fontSize: 17, height: 24 / 17),
      list = weight(600, 18).copyWith(height: 24 / 18),
      text = _base.copyWith(fontSize: 17, height: 24 / 17),
      small = _base.copyWith(fontSize: 15, height: 21 / 15);

  /// A weight between two of the font's own, for buttons.
  static TextStyle weight(double weight, double size) => _base.copyWith(
    fontSize: size,
    fontWeight: FontWeight.values[(weight ~/ 100) - 1],
    fontVariations: [FontVariation('wght', max(400, weight))],
  );
}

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
  static const _grows = 1.2, _large = 32.0, _smallest = 24.0, _inset = 1.5;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      // Words as small as the text under them grow with it, or large text would leave a title the smallest.
      final all = MediaQuery.textScalerOf(context);
      final scaler = fixed
          ? TextScaler.noScaling
          : style.fontSize! < _large
          ? all
          : all.clamp(maxScaleFactor: _grows);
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
          // Its ink begins a little inside its box.
          return width <= constraints.maxWidth - _inset;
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
      // The narrow cut begins almost on its box; the words' letters stand further in.
      final bearing = style.fontFamily == AppType.tight ? 0.012 : 0.05;
      return Transform.translate(
        offset: Offset(_inset - (bearing + spacing / 2) * scaler.scale(size), 0),
        child: header ? Semantics(header: true, child: words) : words,
      );
    },
  );
}
