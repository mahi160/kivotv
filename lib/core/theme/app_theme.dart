import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'app_spacing.dart';

/// Central theme factory for Kivo.
///
/// Fonts are bundled (assets/fonts/) so the UI, including Bangla labels,
/// renders correctly on first launch with no internet.
///
/// Sizes are in dp for a 960×540 dp TV screen: four text sizes do all the
/// work at sofa distance (28 title, 17 heading, 14 body, 12 small).
abstract final class AppTheme {
  static const fontFamily = 'Hind Siliguri';

  /// Used for the Kivo wordmark only.
  static const wordmarkFamily = 'Galada';

  static ThemeData light([KivoPalette palette = KivoPalette.paan]) =>
      build(palette, Brightness.light);
  static ThemeData dark([KivoPalette palette = KivoPalette.paan]) =>
      build(palette, Brightness.dark);

  static ThemeData build(KivoPalette palette, Brightness brightness) {
    final c = palette.colors(brightness);
    final radius = BorderRadius.circular(AppSpacing.radius);

    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: c.focus,
      onPrimary: c.ink,
      secondary: c.focus,
      onSecondary: c.ink,
      tertiary: c.focus,
      onTertiary: c.ink,
      error: c.live,
      onError: Colors.white,
      surface: c.night,
      onSurface: c.text,
      onSurfaceVariant: c.muted,
      surfaceContainerHighest: c.panelHi,
      outline: c.muted,
    );

    final text = _buildTextTheme(c);
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      fontFamily: fontFamily,
      extensions: [c],
      scaffoldBackgroundColor: c.night,
      canvasColor: c.night,
      textTheme: text,
      primaryTextTheme: text,
      focusColor: Colors.transparent,
      progressIndicatorTheme: ProgressIndicatorThemeData(color: c.focus),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.panel,
        labelStyle: text.bodyMedium,
        hintStyle: text.bodyMedium,
        prefixIconColor: c.muted,
        border: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: c.focus, width: AppSpacing.focusWidth),
        ),
      ),
      textSelectionTheme: TextSelectionThemeData(cursorColor: c.focus),
      dialogTheme: DialogThemeData(
        backgroundColor: c.panel,
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: c.text,
        contentTextStyle: text.titleMedium?.copyWith(color: c.night),
      ),
    );
  }

  static TextTheme _buildTextTheme(KivoColors c) {
    TextStyle hind(double size, FontWeight weight, Color color) => TextStyle(
      fontFamily: fontFamily,
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: 1.2,
    );

    return TextTheme(
      displayLarge: hind(
        28,
        FontWeight.w700,
        c.text,
      ).copyWith(height: 1.05, letterSpacing: -0.3),
      headlineLarge: hind(22, FontWeight.w700, c.text),
      headlineMedium: hind(17, FontWeight.w600, c.text),
      titleLarge: hind(17, FontWeight.w600, c.text),
      titleMedium: hind(14, FontWeight.w600, c.text),
      titleSmall: hind(14, FontWeight.w600, c.text),
      bodyLarge: hind(14, FontWeight.w500, c.text),
      bodyMedium: hind(12, FontWeight.w500, c.muted),
      bodySmall: hind(12, FontWeight.w500, c.muted),
      labelLarge: hind(14, FontWeight.w600, c.text),
    );
  }
}
