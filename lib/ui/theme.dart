/// The colours and the look of the app.
///
/// Every colour is said here once, in light and dark: [AppColors], the roles of a page.
/// test/contrast_test.dart holds them readable. Widgets ask context.colors. The copies are the window
/// colour in android/.../values*/colors.xml and the logo's own colours in shapes.dart.
library;

import 'package:material_ui/material_ui.dart';

/// Which theme the app shows. Settings changes this.
final themeMode = ValueNotifier(ThemeMode.system);

/// White and orange, and their dark. Orange marks one thing on a screen. An error is said in words, in
/// [ink], with no colour of its own.
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.bg,
    required this.up,
    required this.up2,
    required this.planned,
    required this.ink,
    required this.dim,
    required this.line,
    required this.hot,
    required this.mark,
    required this.onHot,
  });

  /// [bg] the page, [up] a quiet or pressed surface, [up2] a hairline's colour where it is a mark.
  final Color bg, up, up2;

  /// What must reach three to one on [bg] without words.
  final Color planned;

  /// Words, second words, and hairlines.
  final Color ink, dim, line;

  /// The one action of a screen, what happens at this moment, and what stands on [hot].
  final Color hot, mark, onHot;

  static const light = AppColors(
    bg: Color(0xffffffff),
    up: Color(0xfff2f2f1),
    up2: Color(0xffe4e4e2),
    planned: Color(0xff8a8a87),
    ink: Color(0xff121212),
    dim: Color(0xff5d5d5b),
    line: Color(0xffe4e4e2),
    hot: Color(0xfff0531f),
    mark: Color(0xfff0531f),
    onHot: Color(0xff121212),
  );

  static const dark = AppColors(
    bg: Color(0xff0e0e0e),
    up: Color(0xff1d1d1d),
    up2: Color(0xff2a2a2a),
    planned: Color(0xff767674),
    ink: Color(0xfff2f2f0),
    dim: Color(0xffa5a5a2),
    line: Color(0xff2a2a2a),
    hot: Color(0xffff7a45),
    mark: Color(0xffff7a45),
    onHot: Color(0xff121212),
  );

  @override
  AppColors copyWith({
    Color? bg,
    Color? up,
    Color? up2,
    Color? planned,
    Color? ink,
    Color? dim,
    Color? line,
    Color? hot,
    Color? mark,
    Color? onHot,
  }) => AppColors(
    bg: bg ?? this.bg,
    up: up ?? this.up,
    up2: up2 ?? this.up2,
    planned: planned ?? this.planned,
    ink: ink ?? this.ink,
    dim: dim ?? this.dim,
    line: line ?? this.line,
    hot: hot ?? this.hot,
    mark: mark ?? this.mark,
    onHot: onHot ?? this.onHot,
  );

  @override
  AppColors lerp(AppColors? other, double t) {
    if (other == null) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppColors(
      bg: mix(bg, other.bg),
      up: mix(up, other.up),
      up2: mix(up2, other.up2),
      planned: mix(planned, other.planned),
      ink: mix(ink, other.ink),
      dim: mix(dim, other.dim),
      line: mix(line, other.line),
      hot: mix(hot, other.hot),
      mark: mix(mark, other.mark),
      onHot: mix(onHot, other.onHot),
    );
  }
}

extension AppColorsOfContext on BuildContext {
  AppColors get colors => Theme.of(this).extension<AppColors>()!;
}

abstract final class AppTheme {
  static final dark = _build(AppColors.dark, Brightness.dark);
  static final light = _build(AppColors.light, Brightness.light);

  static ThemeData _build(AppColors c, Brightness brightness) {
    TextStyle style(double size, FontWeight weight, {double spacing = 0, double height = 1.4}) => TextStyle(
      fontFamily: 'Geist',
      fontFeatures: const [FontFeature.tabularFigures()],
      fontSize: size,
      fontWeight: weight,
      fontVariations: [FontVariation('wght', weight.value.toDouble())],
      letterSpacing: spacing,
      height: height,
      leadingDistribution: TextLeadingDistribution.even,
      color: c.ink,
    );
    const regular = FontWeight.w400, medium = FontWeight.w500, semi = FontWeight.w600;
    TextStyle big(double size, double line, {FontWeight weight = semi, double tracking = -0.024}) =>
        style(size, weight, spacing: size * tracking, height: line / size);
    const round = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(20)));
    const field = BorderRadius.all(Radius.circular(14));

    return ThemeData(
      brightness: brightness,
      fontFamily: 'Geist',
      extensions: [c],
      colorScheme: ColorScheme(
        brightness: brightness,
        primary: c.ink,
        onPrimary: c.bg,
        secondary: c.hot,
        onSecondary: c.onHot,
        error: c.ink,
        onError: c.bg,
        surface: c.bg,
        onSurface: c.ink,
        onSurfaceVariant: c.dim,
        surfaceContainerLowest: c.up,
        surfaceContainerLow: c.up,
        surfaceContainer: c.up,
        surfaceContainerHigh: c.up,
        surfaceContainerHighest: c.up2,
        outline: c.line,
        outlineVariant: c.line,
        surfaceTint: Colors.transparent,
        shadow: Colors.transparent,
      ),
      scaffoldBackgroundColor: c.bg,
      textTheme: TextTheme(
        displayLarge: big(132, 132, weight: FontWeight.w300, tracking: -0.055), // rest time
        displayMedium: big(64, 68, weight: medium, tracking: -0.04), // set values
        displaySmall: big(88, 88, weight: medium, tracking: -0.05), // a figure that is the point
        headlineLarge: big(34, 38), // page heading and exercise name
        headlineMedium: big(20, 26, tracking: -0.012), // a part, a plain sentence
        headlineSmall: big(20, 26, tracking: -0.012), // names of routines
        titleLarge: big(17, 24, tracking: -0.006), // main button
        titleMedium: style(17, medium, height: 24 / 17), // names and titles
        titleSmall: style(17, medium, height: 24 / 17),
        bodyLarge: style(17, regular, height: 24 / 17),
        bodyMedium: style(15, regular, height: 21 / 15),
        bodySmall: style(15, regular, height: 21 / 15),
        labelLarge: style(15, medium, height: 21 / 15), // actions
        labelMedium: style(12, medium, height: 16 / 12),
        labelSmall: style(13, regular),
      ),
      // The design is flat: no ripples, shadows or tinted surfaces.
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      appBarTheme: AppBarTheme(backgroundColor: c.bg, elevation: 0, scrolledUnderElevation: 0),
      dividerTheme: DividerThemeData(color: c.line, thickness: 1, space: 1),
      iconTheme: IconThemeData(color: c.ink),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.bg,
        modalBackgroundColor: c.bg,
        elevation: 0,
        modalElevation: 0,
        modalBarrierColor: const Color(0x52000000),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      ),
      dialogTheme: DialogThemeData(backgroundColor: c.bg, elevation: 0, shape: round),
      // Underline borders without a line keep a floating label inside the fill.
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.up,
        hintStyle: TextStyle(color: c.dim),
        labelStyle: TextStyle(color: c.dim),
        floatingLabelStyle: TextStyle(color: c.dim),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: const UnderlineInputBorder(borderRadius: field, borderSide: BorderSide.none),
        enabledBorder: const UnderlineInputBorder(borderRadius: field, borderSide: BorderSide.none),
        focusedBorder: UnderlineInputBorder(
          borderRadius: field,
          borderSide: BorderSide(color: c.ink, width: 2),
        ),
      ),
      datePickerTheme: const DatePickerThemeData(
        elevation: 0,
        shape: round,
        dayShape: WidgetStatePropertyAll(CircleBorder()),
      ),
      timePickerTheme: const TimePickerThemeData(
        elevation: 0,
        shape: round,
        hourMinuteShape: StadiumBorder(),
        dayPeriodShape: StadiumBorder(),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: c.ink, linearTrackColor: c.up2),
      textSelectionTheme: TextSelectionThemeData(cursorColor: c.ink, selectionHandleColor: c.ink),
      cardTheme: const CardThemeData(elevation: 0, shape: round),
      // A note over the page: ink on the background's colour turned round.
      snackBarTheme: SnackBarThemeData(
        elevation: 0,
        behavior: SnackBarBehavior.floating,
        backgroundColor: c.ink,
        contentTextStyle: style(16, semi).copyWith(color: c.bg),
        actionTextColor: c.bg,
        shape: const RoundedRectangleBorder(borderRadius: field),
        insetPadding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      ),
    );
  }
}
