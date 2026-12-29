import 'package:material_ui/material_ui.dart';

/// Which theme the app shows. Settings changes this.
final themeMode = ValueNotifier(ThemeMode.system);

/// The colours of the approved design.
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
    required this.hotText,
  });

  /// Two steps up from the background: [up] for docks and tiles, [up2] for controls.
  final Color bg, up, up2;

  /// The fill of a planned day: three to one against [bg], so it is not taken for rest.
  final Color planned;
  final Color ink, dim, line;

  /// Only for working muscles and finished work, never for decoration. [hotText] is its readable form.
  final Color hot, hotText;

  static const dark = AppColors(
    bg: Color(0xff0b0c0d),
    up: Color(0xff141618),
    up2: Color(0xff212427),
    planned: Color(0xff62666a),
    ink: Color(0xfffafafa),
    dim: Color(0xff969ba0),
    line: Color(0xff1e2123),
    hot: Color(0xfff0383b),
    hotText: Color(0xffff6a66),
  );

  static const light = AppColors(
    bg: Color(0xfff4f4f2),
    up: Color(0xffffffff),
    up2: Color(0xffe2e3e1),
    planned: Color(0xff85888a),
    ink: Color(0xff0f1011),
    dim: Color(0xff5c6063),
    line: Color(0xffdcdddb),
    hot: Color(0xffe02a30),
    hotText: Color(0xffb81e25),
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
    Color? hotText,
  }) => AppColors(
    bg: bg ?? this.bg,
    up: up ?? this.up,
    up2: up2 ?? this.up2,
    planned: planned ?? this.planned,
    ink: ink ?? this.ink,
    dim: dim ?? this.dim,
    line: line ?? this.line,
    hot: hot ?? this.hot,
    hotText: hotText ?? this.hotText,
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
      hotText: mix(hotText, other.hotText),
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
    TextStyle style(double size, FontWeight weight, {double spacing = 0, double height = 1.4, bool lean = false}) =>
        TextStyle(
          fontFamily: 'HankenGrotesk',
          fontFeatures: const [FontFeature.tabularFigures()],
          fontSize: size,
          fontWeight: weight,
          fontStyle: lean ? FontStyle.italic : null,
          letterSpacing: spacing,
          height: height,
          color: c.ink,
        );
    const regular = FontWeight.w400, semi = FontWeight.w600;
    // Headings and big numbers lean like the logo.
    TextStyle big(double size, double height) =>
        style(size, FontWeight.w800, spacing: size * -0.045, height: height, lean: true);
    const flat = RoundedRectangleBorder();
    const sharp = BorderRadius.all(Radius.circular(3));

    return ThemeData(
      brightness: brightness,
      fontFamily: 'HankenGrotesk',
      extensions: [c],
      colorScheme: ColorScheme(
        brightness: brightness,
        primary: c.ink,
        onPrimary: c.bg,
        secondary: c.hot,
        onSecondary: Colors.white,
        error: c.hotText,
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
        backgroundColor: c.up,
        modalBackgroundColor: c.up,
        elevation: 0,
        modalElevation: 0,
        modalBarrierColor: const Color(0xaa000000),
        shape: flat,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.up,
        elevation: 0,
        shape: const RoundedRectangleBorder(borderRadius: sharp),
      ),
      // Underline borders without a line keep a floating label inside the fill.
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.up2,
        hintStyle: TextStyle(color: c.dim),
        labelStyle: TextStyle(color: c.dim),
        floatingLabelStyle: TextStyle(color: c.dim),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        border: const UnderlineInputBorder(borderRadius: sharp, borderSide: BorderSide.none),
        enabledBorder: const UnderlineInputBorder(borderRadius: sharp, borderSide: BorderSide.none),
        focusedBorder: UnderlineInputBorder(
          borderRadius: sharp,
          borderSide: BorderSide(color: c.ink, width: 2),
        ),
      ),
      datePickerTheme: const DatePickerThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: sharp),
        dayShape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: sharp)),
      ),
      timePickerTheme: const TimePickerThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: sharp),
        hourMinuteShape: RoundedRectangleBorder(borderRadius: sharp),
        dayPeriodShape: RoundedRectangleBorder(borderRadius: sharp),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: c.ink, linearTrackColor: c.up2),
      textSelectionTheme: TextSelectionThemeData(cursorColor: c.ink, selectionHandleColor: c.ink),
      cardTheme: const CardThemeData(elevation: 0, shape: flat),
      // A note over the page: ink on the background's colour turned round.
      snackBarTheme: SnackBarThemeData(
        elevation: 0,
        behavior: SnackBarBehavior.floating,
        backgroundColor: c.ink,
        contentTextStyle: style(15, semi).copyWith(color: c.bg),
        actionTextColor: c.bg,
        shape: const RoundedRectangleBorder(borderRadius: sharp),
        insetPadding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
      ),
    );
  }
}
