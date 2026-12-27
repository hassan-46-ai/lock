import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Colours: built only from #ccd6dd, #233032 and #19191a (plus tints of them).
class Palette {
  final Color bg;
  final Color surface;
  final Color surface2; // second stop of the card gradient
  final Color border; // hairline
  final Color border2; // stronger hairline
  final Color text;
  final Color muted;
  final Color accent; // buttons, rings, filled elements
  final Color accentText; // accent used for text and icons
  final Color onAccent; // text/icons on top of [accent]
  final Color accentSoft;
  final Color good;
  final Color goodSoft;
  final Color warn;
  final Color danger;

  const Palette({
    required this.bg,
    required this.surface,
    required this.surface2,
    required this.border,
    required this.border2,
    required this.text,
    required this.muted,
    required this.accent,
    required this.accentText,
    required this.onAccent,
    required this.accentSoft,
    required this.good,
    required this.goodSoft,
    required this.warn,
    required this.danger,
  });

  static const light = Palette(
    bg: Color(0xFFCCD6DD),
    surface: Color(0xFFE8EEF1),
    surface2: Color(0xFFDDE5EA),
    border: Color(0x24233032),
    border2: Color(0x57233032),
    text: Color(0xFF19191A),
    muted: Color(0xFF46565C),
    accent: Color(0xFF233032),
    accentText: Color(0xFF233032),
    onAccent: Color(0xFFE8EEF1),
    accentSoft: Color(0xFFB8C7D0),
    good: Color(0xFF1B5E3F),
    goodSoft: Color(0xFFBFE3D0),
    warn: Color(0xFF8A5A00),
    danger: Color(0xFFB3261E),
  );

  static const dark = Palette(
    bg: Color(0xFF19191A),
    surface: Color(0xFF233032),
    surface2: Color(0xFF1E2A2C),
    border: Color(0x1FCCD6DD),
    border2: Color(0x4DCCD6DD),
    text: Color(0xFFCCD6DD),
    muted: Color(0xFF93A4AC),
    accent: Color(0xFFCCD6DD),
    accentText: Color(0xFFCCD6DD),
    onAccent: Color(0xFF19191A),
    accentSoft: Color(0xFF2F4245),
    good: Color(0xFF7FD6AB),
    goodSoft: Color(0xFF1C3A30),
    warn: Color(0xFFE0A84B),
    danger: Color(0xFFFF8A80),
  );

  static Palette of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;
}

/// Serif display type used for headings and numbers.
class AppFonts {
  static TextStyle display(
      double size, {
        Color? color,
        FontWeight weight = FontWeight.w600,
        FontStyle? style,
      }) => GoogleFonts.cormorantGaramond(
    fontSize: size,
    fontWeight: weight,
    fontStyle: style,
    color: color,
    height: 1.05,
    letterSpacing: -0.3,
  );
}

/// Applies Manrope to every style of Flutter's own text theme.
///
/// We build the TextTheme ourselves (and only ask google_fonts for single
/// TextStyles) because GoogleFonts.manropeTextTheme returned a TextTheme type
/// that did not match ThemeData's on some Flutter versions.
TextTheme _manrope(TextTheme t, Palette p) {
  TextStyle? f(TextStyle? s) =>
      s == null ? null : GoogleFonts.manrope(textStyle: s, color: p.text);
  return TextTheme(
    displayLarge: f(t.displayLarge),
    displayMedium: f(t.displayMedium),
    displaySmall: f(t.displaySmall),
    headlineLarge: f(t.headlineLarge),
    headlineMedium: f(t.headlineMedium),
    headlineSmall: f(t.headlineSmall),
    titleLarge: f(t.titleLarge),
    titleMedium: f(t.titleMedium),
    titleSmall: f(t.titleSmall),
    bodyLarge: f(t.bodyLarge),
    bodyMedium: f(t.bodyMedium),
    bodySmall: f(t.bodySmall),
    labelLarge: f(t.labelLarge),
    labelMedium: f(t.labelMedium),
    labelSmall: f(t.labelSmall),
  );
}

ThemeData buildTheme(Brightness brightness) {
  final p = brightness == Brightness.dark ? Palette.dark : Palette.light;
  final scheme =
  ColorScheme.fromSeed(
    seedColor: p.accent,
    brightness: brightness,
  ).copyWith(
    primary: p.accent,
    onPrimary: p.onAccent,
    surface: p.surface,
    onSurface: p.text,
    outline: p.border,
    error: p.danger,
  );

  OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(16),
    borderSide: BorderSide(color: c, width: w),
  );

  final base = ThemeData(brightness: brightness).textTheme;

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: p.bg,
    canvasColor: p.bg,
    dividerColor: p.border,
    textTheme: _manrope(base, p),
    appBarTheme: AppBarTheme(
      backgroundColor: p.bg,
      foregroundColor: p.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      hintStyle: TextStyle(color: p.muted),
      border: border(p.border2),
      enabledBorder: border(p.border2),
      focusedBorder: border(p.accent, 1.6),
      errorBorder: border(p.danger),
      focusedErrorBorder: border(p.danger, 1.6),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: p.accent,
        foregroundColor: p.onAccent,
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(
          fontWeight: FontWeight.w700,
          letterSpacing: 0.3,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: p.text,
        side: BorderSide(color: p.border2),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: p.accentText),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: p.text,
      contentTextStyle: TextStyle(color: p.bg),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  );
}