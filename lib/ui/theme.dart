/// The colours and the look of the app, and the four times of day of the scene.
///
/// Every colour is said here once: [AppColors] the roles of a page in light and dark, [Skies] those
/// of the scenes. test/contrast_test.dart holds the roles readable. Widgets ask context.colors.
/// The one other copy is the window colour in android/.../values*/colors.xml.
library;

import 'package:material_ui/material_ui.dart';

/// The four times of day of the scene.
enum Time { day, rest, done, night }

/// Which theme the app shows. Settings changes this.
final themeMode = ValueNotifier(ThemeMode.system);

/// The colours: black night and hot orange. An error is said in words, in [ink], with no colour of its own.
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

  /// [up] for quiet round buttons and a planned day, [up2] for the dots of days without training.
  final Color bg, up, up2;

  /// What must reach three to one on [bg] without words.
  final Color planned;
  final Color ink, dim, line;

  /// Done, and nothing else, never the only sign of it. [hot] for large areas and marks with a tick,
  /// [mark] for small dots without one, [onHot] for what stands on [hot].
  final Color hot, mark, onHot;

  static const dark = AppColors(
    bg: Color(0xff0c0b0b),
    up: Color(0xff1c1b1a),
    up2: Color(0xff33302e),
    planned: Color(0xff8b8580),
    ink: Color(0xfff6f3f1),
    dim: Color(0xffaba6a2),
    line: Color(0xff33302e),
    hot: Color(0xffff8a2b),
    mark: Color(0xffff8a2b),
    onHot: Color(0xff0c0b0b),
  );

  static const light = AppColors(
    bg: Color(0xfffdf6ef),
    up: Color(0xffefe6df),
    up2: Color(0xffd3cbc3),
    planned: Color(0xff8b8580),
    ink: Color(0xff0c0b0b),
    dim: Color(0xff5e5955),
    line: Color(0xffd3cbc3),
    hot: Color(0xffff8a2b),
    mark: Color(0xffd65f1c),
    onHot: Color(0xff0c0b0b),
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

/// The colours of the scene: the sky, the sun with its two bands, and two hills before the ground.
/// [near] is the nearest hill at a rest; by day and when done the page itself is the nearest.
typedef SkyColors = ({Color sky, Color sun, Color inner, Color outer, Color far, Color middle, Color near});

abstract final class Skies {
  static const day = (
    sky: Color(0xffff7a45),
    sun: Color(0xfffff0d9),
    inner: Color(0xffffb45c),
    outer: Color(0xffff9a45),
    far: Color(0xfff0522b),
    middle: Color(0xff262423),
    near: Color(0xfffdf6ef),
  );
  static const done = (
    sky: Color(0xffff8a2b),
    sun: Color(0xfffff0d9),
    inner: Color(0xffffcb85),
    outer: Color(0xffffb45c),
    far: Color(0xfff0522b),
    middle: Color(0xff262423),
    near: Color(0xfffdf6ef),
  );

  /// Dusk: the rest in both themes, and the day and the done day of the dark one.
  static const dusk = (
    sky: Color(0xff1a1918),
    sun: Color(0xffff8a2b),
    inner: Color(0xff403c39),
    outer: Color(0xff262423),
    far: Color(0xff302d2b),
    middle: Color(0xff131212),
    near: Color(0xff0c0b0b),
  );

  static SkyColors of(BuildContext context, Time time) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return switch (time) {
      Time.night => night,
      Time.rest => dusk,
      // Done is orange in both themes; the day is the dusk of a dark room.
      Time.done => done,
      Time.day => dark ? dusk : day,
    };
  }

  /// One's year: the stars are apricot, pale and faint.
  static const night = (
    sky: Color(0xff0c0b0b),
    sun: Color(0xffff8a2b),
    inner: Color(0xfff6f3f1),
    outer: Color(0xffaba6a2),
    far: Color(0xff302d2b),
    middle: Color(0xff131212),
    near: Color(0xff0c0b0b),
  );
}

extension AppColorsOfContext on BuildContext {
  AppColors get colors => Theme.of(this).extension<AppColors>()!;
}

abstract final class AppTheme {
  static final dark = _build(AppColors.dark, Brightness.dark);
  static final light = _build(AppColors.light, Brightness.light);

  static ThemeData _build(AppColors c, Brightness brightness) {
    TextStyle style(double size, FontWeight weight, {double spacing = 0, double height = 1.4}) => TextStyle(
      fontFamily: 'HankenGrotesk',
      fontFeatures: const [FontFeature.tabularFigures()],
      fontSize: size,
      fontWeight: weight,
      fontVariations: [FontVariation('wght', weight.value.toDouble())],
      letterSpacing: spacing,
      height: height,
      color: c.ink,
    );
    const regular = FontWeight.w400, semi = FontWeight.w600;
    // Headings and big numbers: upright, between two of the font's weights, set close.
    TextStyle big(double size, double height) => style(
      size,
      FontWeight.w500,
      spacing: size * -0.05,
      height: height,
    ).copyWith(fontVariations: const [FontVariation('wght', 480)]);
    const round = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(32)));
    const field = BorderRadius.all(Radius.circular(28));

    return ThemeData(
      brightness: brightness,
      fontFamily: 'HankenGrotesk',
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
        displayLarge: big(108, 1), // rest time
        displayMedium: big(72, 1), // set values
        displaySmall: big(88, 0.95), // name of the next routine
        headlineLarge: big(30, 1.05), // page heading and exercise name
        headlineMedium: big(24, 1.2), // plain sentence
        headlineSmall: big(26, 1.1), // tab title and routine names
        titleLarge: big(19, 1.2), // main button
        titleMedium: style(17, semi), // names and titles
        titleSmall: style(16, semi),
        bodyLarge: style(16, regular),
        bodyMedium: style(15, regular),
        bodySmall: style(14, regular),
        labelLarge: style(15, semi), // actions
        labelMedium: style(13, regular),
        labelSmall: style(13, regular),
      ),
      // The design is flat: no ripples, shadows or tinted surfaces.
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      appBarTheme: AppBarTheme(backgroundColor: c.bg, elevation: 0, scrolledUnderElevation: 0),
      dividerTheme: DividerThemeData(color: c.line, thickness: 1, space: 1),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.bg,
        modalBackgroundColor: c.bg,
        elevation: 0,
        modalElevation: 0,
        modalBarrierColor: const Color(0xaa000000),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(32))),
      ),
      dialogTheme: DialogThemeData(backgroundColor: c.up, elevation: 0, shape: round),
      // Underline borders without a line keep a floating label inside the fill.
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.up,
        hintStyle: TextStyle(color: c.dim),
        labelStyle: TextStyle(color: c.dim),
        floatingLabelStyle: TextStyle(color: c.dim),
        contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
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
        shape: const StadiumBorder(),
        insetPadding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      ),
    );
  }
}
