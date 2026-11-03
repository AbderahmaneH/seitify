import 'package:flutter/material.dart';

import 'motion.dart';

/// Every colour the app uses. It lives in the theme so that switching between light and dark
/// fades each colour across instead of snapping.
///
/// Nothing is pure black or pure white, which is what makes a screen tiring to look at, and the
/// accent only marks what is active or can be tapped.
@immutable
class Palette extends ThemeExtension<Palette> {
  const Palette({
    required this.background,
    required this.surface,
    required this.raised,
    required this.line,
    required this.accent,
    required this.onAccent,
    required this.text,
    required this.muted,
    required this.faint,
    required this.danger,
    required this.success,
    required this.covers,
  });

  /// Deep ink with warm apricot.
  static const dark = Palette(
    background: Color(0xFF0F1416),
    surface: Color(0xFF171E21),
    raised: Color(0xFF212A2E),
    line: Color(0xFF2C363B),
    accent: Color(0xFFF2B27E),
    onAccent: Color(0xFF2B1A0C),
    text: Color(0xFFECEEEA),
    muted: Color(0xFF9FABAC),
    faint: Color(0xFF7C888C),
    danger: Color(0xFFEE8F80),
    success: Color(0xFF8FD0AE),
    covers: [
      Color(0xFF2F4A52),
      Color(0xFF4A3F35),
      Color(0xFF3B4A3A),
      Color(0xFF473A4C),
      Color(0xFF3A4259),
      Color(0xFF523A3A),
    ],
  );

  /// Soft fog with deep copper, the same two ideas in daylight.
  static const light = Palette(
    background: Color(0xFFEEF0EC),
    surface: Color(0xFFF8F9F6),
    raised: Color(0xFFE1E5E0),
    line: Color(0xFFD2D8D2),
    accent: Color(0xFFA34A16),
    onAccent: Color(0xFFFFF6EE),
    text: Color(0xFF17211F),
    muted: Color(0xFF52605C),
    faint: Color(0xFF6B7873),
    danger: Color(0xFFB3392B),
    success: Color(0xFF1E7A4E),
    covers: [
      Color(0xFFC3D8D7),
      Color(0xFFE2D2BF),
      Color(0xFFCDDCC5),
      Color(0xFFDBCEE2),
      Color(0xFFC9D1E4),
      Color(0xFFE5CAC6),
    ],
  );

  final Color background;
  final Color surface;
  final Color raised;
  final Color line;
  final Color accent;
  final Color onAccent;
  final Color text;
  final Color muted;
  final Color faint;
  final Color danger;
  final Color success;

  /// Covers for tracks without art, so a folder of untagged files is not one grey block.
  final List<Color> covers;

  bool get isDark => background.computeLuminance() < 0.5;

  /// The same palette with another accent, matched to this palette's light or dark side.
  Palette withAccent(Accent choice) => copyWith(
        accent: isDark ? choice.dark : choice.light,
        onAccent: isDark ? choice.onDark : choice.onLight,
      );

  @override
  Palette copyWith({Color? accent, Color? onAccent}) => Palette(
        background: background,
        surface: surface,
        raised: raised,
        line: line,
        accent: accent ?? this.accent,
        onAccent: onAccent ?? this.onAccent,
        text: text,
        muted: muted,
        faint: faint,
        danger: danger,
        success: success,
        covers: covers,
      );

  @override
  Palette lerp(Palette? other, double t) {
    if (other == null) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return Palette(
      background: mix(background, other.background),
      surface: mix(surface, other.surface),
      raised: mix(raised, other.raised),
      line: mix(line, other.line),
      accent: mix(accent, other.accent),
      onAccent: mix(onAccent, other.onAccent),
      text: mix(text, other.text),
      muted: mix(muted, other.muted),
      faint: mix(faint, other.faint),
      danger: mix(danger, other.danger),
      success: mix(success, other.success),
      covers: [for (final (i, c) in covers.indexed) mix(c, other.covers[i])],
    );
  }
}

/// An accent colour in two strengths: a soft one for dark screens and a deep one for light.
class Accent {
  const Accent(this.id, this.label, this.dark, this.light, this.onDark, this.onLight);

  final String id;
  final String label;
  final Color dark;
  final Color light;
  final Color onDark;
  final Color onLight;
}

const accents = [
  Accent('apricot', 'Apricot', Color(0xFFF2B27E), Color(0xFFA34A16), Color(0xFF2B1A0C), Color(0xFFFFF6EE)),
  Accent('sage', 'Sage', Color(0xFF9FD3AE), Color(0xFF2B6A45), Color(0xFF0E2416), Color(0xFFF2FBF4)),
  Accent('sky', 'Sky', Color(0xFF9CC8F0), Color(0xFF1F5E96), Color(0xFF0B1E30), Color(0xFFF1F7FD)),
  Accent('rose', 'Rose', Color(0xFFF2A7B5), Color(0xFFA3344C), Color(0xFF2E0E16), Color(0xFFFFF2F4)),
  Accent('lilac', 'Lilac', Color(0xFFC6B3F0), Color(0xFF5B41A3), Color(0xFF1C1236), Color(0xFFF6F2FF)),
];

Accent accentFor(String id) => accents.firstWhere((a) => a.id == id, orElse: () => accents.first);

class Fonts {
  static const display = 'Bricolage';
  static const text = 'Figtree';
  static const figures = [FontFeature.tabularFigures()];
}

class Styles {
  const Styles(this.c);

  final Palette c;

  TextStyle get screenTitle => TextStyle(
        fontFamily: Fonts.display,
        fontSize: 30,
        fontWeight: FontWeight.w800,
        height: 1.1,
        letterSpacing: -0.6,
        color: c.text,
      );
  TextStyle get section => TextStyle(
        fontFamily: Fonts.display,
        fontSize: 19,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        color: c.text,
      );

  // The family is spelled out because ListTile uses these styles without the theme's font.
  TextStyle get rowTitle =>
      TextStyle(fontFamily: Fonts.text, fontSize: 15, fontWeight: FontWeight.w600, color: c.text);
  TextStyle get rowDetail => TextStyle(fontFamily: Fonts.text, fontSize: 13, color: c.muted);
  TextStyle get time => TextStyle(
        fontFamily: Fonts.text,
        fontSize: 12,
        color: c.muted,
        fontFeatures: Fonts.figures,
      );
  TextStyle get note => TextStyle(fontFamily: Fonts.text, fontSize: 13, height: 1.4, color: c.muted);
}

extension ThemeLookup on BuildContext {
  Palette get colors => Theme.of(this).extension<Palette>()!;
  Styles get styles => Styles(colors);
}

ThemeData seitifyTheme(Palette c) {
  final styles = Styles(c);
  final scheme = (c.isDark ? const ColorScheme.dark() : const ColorScheme.light()).copyWith(
    primary: c.accent,
    onPrimary: c.onAccent,
    // Chips, selected states and similar parts read these, and the defaults are an unrelated teal.
    primaryContainer: c.accent,
    onPrimaryContainer: c.onAccent,
    secondary: c.accent,
    onSecondary: c.onAccent,
    secondaryContainer: c.accent,
    onSecondaryContainer: c.onAccent,
    surface: c.background,
    onSurface: c.text,
    onSurfaceVariant: c.muted,
    surfaceContainerHighest: c.raised,
    surfaceContainerHigh: c.raised,
    outline: c.line,
    outlineVariant: c.line,
    error: c.danger,
    onError: c.background,
  );
  final corners = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    brightness: scheme.brightness,
    fontFamily: Fonts.text,
    scaffoldBackgroundColor: c.background,
    extensions: [c],
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: RisePageTransitions()},
    ),
    dividerTheme: DividerThemeData(color: c.line, thickness: 1, space: 1),
    iconTheme: IconThemeData(color: c.muted),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      foregroundColor: c.text,
      titleTextStyle: styles.section,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    listTileTheme: ListTileThemeData(
      iconColor: c.muted,
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      titleTextStyle: styles.rowTitle,
      subtitleTextStyle: styles.rowDetail,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: c.line,
      dragHandleSize: const Size(36, 4),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      titleTextStyle: styles.section,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: c.surface,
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
        foregroundColor: c.text,
        side: BorderSide(color: c.line),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.raised,
      hintStyle: TextStyle(color: c.faint, fontSize: 15),
      prefixIconColor: c.muted,
      suffixIconColor: c.muted,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    ),
    tabBarTheme: TabBarThemeData(
      dividerColor: Colors.transparent,
      labelColor: c.onAccent,
      unselectedLabelColor: c.muted,
      labelStyle: const TextStyle(fontFamily: Fonts.text, fontSize: 14, fontWeight: FontWeight.w700),
      unselectedLabelStyle: const TextStyle(fontFamily: Fonts.text, fontSize: 14, fontWeight: FontWeight.w600),
      indicatorSize: TabBarIndicatorSize.tab,
      indicator: BoxDecoration(
        color: c.accent,
        borderRadius: const BorderRadius.all(Radius.circular(10)),
      ),
      labelPadding: const EdgeInsets.symmetric(horizontal: 14),
      splashFactory: NoSplash.splashFactory,
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? c.onAccent : c.muted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? c.accent : c.raised,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: c.accent,
      thumbColor: c.text,
      inactiveTrackColor: c.line,
      trackHeight: 3,
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6, elevation: 0, pressedElevation: 0),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: c.accent,
      linearTrackColor: c.line,
      circularTrackColor: Colors.transparent,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: c.text,
      contentTextStyle: TextStyle(fontFamily: Fonts.text, color: c.background, fontSize: 14),
      shape: corners,
    ),
  );
}
