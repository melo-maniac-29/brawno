/// The colours and the look of the app.
///
/// Every colour is said here once, in light and dark: [AppColors], the roles of a page.
/// test/ui/contrast_test.dart holds them readable. Widgets ask context.colors. The copies are the window
/// colour in android/.../values*/colors.xml and the logo's own colours in shapes.dart.
///
/// The colour of the whole screen says where one is: white at home (or its dark), black while training
/// and orange when it is done. [Room] makes a page one of the last two, and [roomRoute] goes into it.
library;

import 'package:fit_app/ui/type.dart';
import 'package:flutter/services.dart';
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

  /// The black room, while one trains: the dark colours, with the orange of the logo as it is in the light,
  /// which is the colour of the room that follows.
  static const training = AppColors(
    bg: Color(0xff0e0e0e),
    up: Color(0xff1d1d1d),
    up2: Color(0xff2a2a2a),
    planned: Color(0xff767674),
    ink: Color(0xfff2f2f0),
    dim: Color(0xffa5a5a2),
    line: Color(0xff2a2a2a),
    hot: Color(0xfff0531f),
    mark: Color(0xfff0531f),
    onHot: Color(0xff121212),
  );

  /// The done room: the whole screen is the orange. Only ink is readable on it, so every word and line is
  /// ink, and the one button is ink with white words.
  static const done = AppColors(
    bg: Color(0xfff0531f),
    up: Color(0xffe6501e),
    up2: Color(0xff121212),
    planned: Color(0xff121212),
    ink: Color(0xff121212),
    dim: Color(0xff121212),
    line: Color(0xff121212),
    hot: Color(0xff121212),
    mark: Color(0xff121212),
    onHot: Color(0xffffffff),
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

/// The phone's own bars in the colours of the page: the status bar's signs readable on it, and the
/// navigation bar its ground.
SystemUiOverlayStyle systemBars(ThemeData theme) {
  final bg = theme.extension<AppColors>()!.bg;
  final icons = theme.brightness == Brightness.dark ? Brightness.light : Brightness.dark;
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarBrightness: theme.brightness,
    statusBarIconBrightness: icons,
    systemNavigationBarColor: bg,
    systemNavigationBarDividerColor: bg,
    systemNavigationBarIconBrightness: icons,
    systemNavigationBarContrastEnforced: false,
  );
}

/// A page in another room than home, whatever the phone's theme: its colours, and the phone's bars with
/// them. Sheets opened from inside it are of the room too.
class Room extends StatelessWidget {
  /// Black, while one trains. It is the room, not the dark theme.
  const Room.training({super.key, required this.child}) : _done = false;

  /// Orange, when the workout is done. Nothing else is.
  const Room.done({super.key, required this.child}) : _done = true;
  final bool _done;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = _done ? AppTheme.done : AppTheme.training;
    return AnnotatedRegion(
      value: systemBars(theme),
      child: Theme(data: theme, child: child),
    );
  }
}

/// [page] in the room of [context], with the phone's bars: for a page opened from inside a room, which
/// would otherwise be white in the middle of a workout.
Widget inRoomOf(BuildContext context, Widget page) {
  final theme = Theme.of(context);
  return AnnotatedRegion(
    value: systemBars(theme),
    child: Theme(data: theme, child: page),
  );
}

/// The way into a room: its colour rises from the bottom, where the band that was pressed is, and covers
/// the screen in one short move. What is in the room stands still. With less motion it is there at once.
/// The words of the page left behind are gone first, in a third of the time, under the colour [from] of
/// that page.
Route<T> roomRoute<T>(WidgetBuilder builder, {required Color from, RouteSettings? settings}) =>
    _RoomRoute<T>(builder, from, settings);

class _RoomRoute<T> extends PageRoute<T> {
  _RoomRoute(this.builder, this.from, RouteSettings? settings) : super(settings: settings);
  final WidgetBuilder builder;
  final Color from;

  static const _time = Duration(milliseconds: 320);

  bool get _still => WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations;

  @override
  Duration get transitionDuration => _still ? Duration.zero : _time;

  @override
  Duration get reverseTransitionDuration => _still ? Duration.zero : const Duration(milliseconds: 220);

  @override
  bool get maintainState => true;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) =>
      builder(context);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final part = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
    // Coming back, the room only falls away.
    final gone = animation.status == AnimationStatus.reverse
        ? const AlwaysStoppedAnimation(0.0)
        : CurvedAnimation(parent: animation, curve: const Interval(0, 0.31));
    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          child: FadeTransition(
            opacity: gone,
            child: ColoredBox(color: from),
          ),
        ),
        AnimatedBuilder(
          animation: part,
          builder: (context, child) =>
              ClipRect(key: const ValueKey('room cover'), clipper: _FromBelow(part.value), child: child),
          child: child,
        ),
      ],
    );
  }
}

class _FromBelow extends CustomClipper<Rect> {
  const _FromBelow(this.part);
  final double part;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(0, size.height * (1 - part), size.width, size.height);

  @override
  bool shouldReclip(_FromBelow old) => old.part != part;
}

abstract final class AppTheme {
  static final dark = _build(AppColors.dark, Brightness.dark);
  static final light = _build(AppColors.light, Brightness.light);

  /// The rooms: black while one trains and orange when it is done, whatever the phone is set to.
  static final training = _build(AppColors.training, Brightness.dark), done = _build(AppColors.done, Brightness.light);

  static ThemeData _build(AppColors c, Brightness brightness) {
    TextStyle style(double size, FontWeight weight, {double spacing = 0, double height = 1.4}) => TextStyle(
      fontFamily: AppType.words,
      fontFeatures: const [FontFeature.tabularFigures()],
      fontSize: size,
      fontWeight: weight,
      fontVariations: [FontVariation('wght', weight.value.toDouble())],
      letterSpacing: spacing,
      height: height,
      leadingDistribution: TextLeadingDistribution.even,
      color: c.ink,
    );
    const regular = FontWeight.w400, medium = FontWeight.w500, semi = FontWeight.w600, heavy = FontWeight.w800;
    TextStyle big(TextStyle of) => of.copyWith(color: c.ink);
    const round = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(20)));
    const field = BorderRadius.all(Radius.circular(14));

    return ThemeData(
      brightness: brightness,
      fontFamily: AppType.words,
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
        displayLarge: big(AppType.time), // rest time
        displayMedium: big(AppType.number(1)), // set values
        displaySmall: big(AppType.figure(88)), // a figure that is the point
        headlineLarge: big(AppType.question), // page heading and exercise name
        headlineMedium: style(20, heavy, spacing: -0.2, height: 26 / 20), // a part, a plain sentence
        headlineSmall: style(20, heavy, spacing: -0.2, height: 26 / 20), // names of routines
        titleLarge: style(17, FontWeight.w700, height: 24 / 17), // main button
        titleMedium: style(18, semi, height: 24 / 18), // names and titles
        titleSmall: style(18, semi, height: 24 / 18),
        bodyLarge: style(17, regular, height: 24 / 17),
        bodyMedium: style(15, regular, height: 21 / 15),
        bodySmall: style(15, regular, height: 21 / 15),
        labelLarge: style(15, semi, height: 21 / 15), // actions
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
        // On black the sheet has the page's colour: a hairline says where it begins.
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          side: BorderSide(color: c.line),
        ),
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
