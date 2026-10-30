import 'package:flutter/material.dart';

/// Deep ink with one warm accent. Nothing is pure black or pure white, which is what makes a
/// dark screen tiring at night, and the accent only marks what is active or can be tapped.
class Palette {
  static const background = Color(0xFF0F1416);
  static const surface = Color(0xFF171E21);
  static const raised = Color(0xFF212A2E);
  static const line = Color(0xFF2C363B);
  static const accent = Color(0xFFF2B27E);
  static const onAccent = Color(0xFF2B1A0C);
  static const text = Color(0xFFECEEEA);
  static const muted = Color(0xFF9FABAC);
  static const faint = Color(0xFF6F7C80);
  static const danger = Color(0xFFEE8F80);
  static const success = Color(0xFF8FD0AE);

  /// Covers for tracks without art, so a folder of untagged files is not one grey block.
  static const covers = [
    Color(0xFF2F4A52),
    Color(0xFF4A3F35),
    Color(0xFF3B4A3A),
    Color(0xFF473A4C),
    Color(0xFF3A4259),
    Color(0xFF523A3A),
  ];
}

class Fonts {
  static const display = 'Bricolage';
  static const text = 'Figtree';
  static const figures = [FontFeature.tabularFigures()];
}

class Styles {
  static const screenTitle = TextStyle(
    fontFamily: Fonts.display,
    fontSize: 30,
    fontWeight: FontWeight.w800,
    height: 1.1,
    letterSpacing: -0.6,
    color: Palette.text,
  );
  static const section = TextStyle(
    fontFamily: Fonts.display,
    fontSize: 19,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.2,
    color: Palette.text,
  );
  // The family is spelled out because ListTile uses these styles without the theme's font.
  static const rowTitle = TextStyle(
    fontFamily: Fonts.text,
    fontSize: 15,
    fontWeight: FontWeight.w600,
    color: Palette.text,
  );
  static const rowDetail = TextStyle(fontFamily: Fonts.text, fontSize: 13, color: Palette.muted);
  static const time = TextStyle(
    fontFamily: Fonts.text,
    fontSize: 12,
    color: Palette.muted,
    fontFeatures: Fonts.figures,
  );
}

ThemeData seitifyTheme() {
  const scheme = ColorScheme.dark(
    primary: Palette.accent,
    onPrimary: Palette.onAccent,
    secondary: Palette.accent,
    onSecondary: Palette.onAccent,
    surface: Palette.background,
    onSurface: Palette.text,
    onSurfaceVariant: Palette.muted,
    surfaceContainerHighest: Palette.raised,
    surfaceContainerHigh: Palette.raised,
    outline: Palette.line,
    outlineVariant: Palette.line,
    error: Palette.danger,
    onError: Palette.background,
  );
  final corners = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: Fonts.text,
    scaffoldBackgroundColor: Palette.background,
    splashFactory: InkSparkle.splashFactory,
    dividerTheme: const DividerThemeData(color: Palette.line, thickness: 1, space: 1),
    iconTheme: const IconThemeData(color: Palette.muted),
    appBarTheme: const AppBarTheme(
      backgroundColor: Palette.background,
      surfaceTintColor: Colors.transparent,
      foregroundColor: Palette.text,
      titleTextStyle: Styles.section,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    listTileTheme: const ListTileThemeData(
      iconColor: Palette.muted,
      contentPadding: EdgeInsets.symmetric(horizontal: 20),
      titleTextStyle: Styles.rowTitle,
      subtitleTextStyle: Styles.rowDetail,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Palette.surface,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: Palette.line,
      dragHandleSize: Size(36, 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Palette.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      titleTextStyle: Styles.section,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: Palette.raised,
      surfaceTintColor: Colors.transparent,
      shape: corners,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 48),
        shape: corners,
        textStyle: const TextStyle(fontFamily: Fonts.text, fontSize: 15, fontWeight: FontWeight.w700),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: corners,
        textStyle: const TextStyle(fontFamily: Fonts.text, fontSize: 14, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 44),
        shape: corners,
        foregroundColor: Palette.text,
        side: const BorderSide(color: Palette.line),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Palette.raised,
      hintStyle: const TextStyle(color: Palette.faint, fontSize: 15),
      prefixIconColor: Palette.muted,
      suffixIconColor: Palette.muted,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    ),
    tabBarTheme: const TabBarThemeData(
      dividerColor: Colors.transparent,
      labelColor: Palette.onAccent,
      unselectedLabelColor: Palette.muted,
      labelStyle: TextStyle(fontFamily: Fonts.text, fontSize: 14, fontWeight: FontWeight.w700),
      unselectedLabelStyle: TextStyle(fontFamily: Fonts.text, fontSize: 14, fontWeight: FontWeight.w600),
      indicatorSize: TabBarIndicatorSize.tab,
      indicator: BoxDecoration(
        color: Palette.accent,
        borderRadius: BorderRadius.all(Radius.circular(10)),
      ),
      labelPadding: EdgeInsets.symmetric(horizontal: 14),
      splashFactory: NoSplash.splashFactory,
      overlayColor: WidgetStatePropertyAll(Colors.transparent),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? Palette.onAccent : Palette.muted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? Palette.accent : Palette.raised,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: Palette.accent,
      thumbColor: Palette.text,
      inactiveTrackColor: Palette.line,
      trackHeight: 3,
      overlayShape: RoundSliderOverlayShape(overlayRadius: 16),
      thumbShape: RoundSliderThumbShape(enabledThumbRadius: 6, elevation: 0, pressedElevation: 0),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: Palette.accent,
      linearTrackColor: Palette.line,
      circularTrackColor: Colors.transparent,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: Palette.raised,
      contentTextStyle: const TextStyle(fontFamily: Fonts.text, color: Palette.text, fontSize: 14),
      shape: corners,
    ),
  );
}
