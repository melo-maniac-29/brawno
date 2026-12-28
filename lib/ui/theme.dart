import 'package:material_ui/material_ui.dart';

/// Which theme the app shows. Settings changes this.
final themeMode = ValueNotifier(ThemeMode.system);

/// The colours of the approved design.
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.bg,
    required this.up,
    required this.ink,
    required this.dim,
    required this.line,
    required this.hot,
    required this.hotText,
    required this.pale,
  });

  final Color bg, up, ink, dim, line, hot, hotText, pale;

  static const dark = AppColors(
    bg: Color(0xff141517),
    up: Color(0xff1f2124),
    ink: Color(0xfff4f4f3),
    dim: Color(0xffa4a8ab),
    line: Color(0xff2c2f32),
    hot: Color(0xffff6f61),
    hotText: Color(0xffff8a7e),
    pale: Color(0xffffb5ab),
  );

  static const light = AppColors(
    bg: Color(0xffeef0f1),
    up: Color(0xffffffff),
    ink: Color(0xff17181a),
    dim: Color(0xff5a5f63),
    line: Color(0xffd3d7d9),
    hot: Color(0xffff6f61),
    hotText: Color(0xffb93426),
    pale: Color(0xffffb5ab),
  );

  @override
  AppColors copyWith({
    Color? bg,
    Color? up,
    Color? ink,
    Color? dim,
    Color? line,
    Color? hot,
    Color? hotText,
    Color? pale,
  }) => AppColors(
    bg: bg ?? this.bg,
    up: up ?? this.up,
    ink: ink ?? this.ink,
    dim: dim ?? this.dim,
    line: line ?? this.line,
    hot: hot ?? this.hot,
    hotText: hotText ?? this.hotText,
    pale: pale ?? this.pale,
  );

  @override
  AppColors lerp(AppColors? other, double t) {
    if (other == null) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppColors(
      bg: mix(bg, other.bg),
      up: mix(up, other.up),
      ink: mix(ink, other.ink),
      dim: mix(dim, other.dim),
      line: mix(line, other.line),
      hot: mix(hot, other.hot),
      hotText: mix(hotText, other.hotText),
      pale: mix(pale, other.pale),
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
    TextStyle style(double size, FontWeight weight, [double spacing = 0, double height = 1.4]) => TextStyle(
      fontFamily: 'HankenGrotesk',
      fontFeatures: const [FontFeature.tabularFigures()],
      fontSize: size,
      fontWeight: weight,
      letterSpacing: spacing,
      height: height,
      color: c.ink,
    );
    const regular = FontWeight.w400, semi = FontWeight.w600, bold = FontWeight.w700;
    const flat = RoundedRectangleBorder();

    return ThemeData(
      brightness: brightness,
      fontFamily: 'HankenGrotesk',
      extensions: [c],
      colorScheme: ColorScheme(
        brightness: brightness,
        primary: c.ink,
        onPrimary: c.bg,
        secondary: c.hot,
        onSecondary: AppColors.light.ink,
        error: c.hotText,
        onError: c.bg,
        surface: c.bg,
        onSurface: c.ink,
        onSurfaceVariant: c.dim,
        surfaceContainerLowest: c.up,
        surfaceContainerLow: c.up,
        surfaceContainer: c.up,
        surfaceContainerHigh: c.up,
        surfaceContainerHighest: c.up,
        outline: c.line,
        outlineVariant: c.line,
        surfaceTint: Colors.transparent,
        shadow: Colors.transparent,
      ),
      scaffoldBackgroundColor: c.bg,
      textTheme: TextTheme(
        displayLarge: style(96, bold, -4, 1), // rest time
        displayMedium: style(54, bold, -1.8, 1.08), // set values
        displaySmall: style(34, bold, -0.6, 1.05), // hero heading
        headlineLarge: style(28, bold, -0.4, 1.12), // page heading
        headlineMedium: style(25, bold, -0.3, 1.2), // plain sentence
        headlineSmall: style(23, bold, -0.2, 1.12), // exercise name
        titleLarge: style(22, bold),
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
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      ),
      dialogTheme: DialogThemeData(backgroundColor: c.up, elevation: 0),
      cardTheme: const CardThemeData(elevation: 0, shape: flat),
      snackBarTheme: const SnackBarThemeData(elevation: 0),
    );
  }
}
