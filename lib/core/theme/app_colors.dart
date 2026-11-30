import 'package:flutter/material.dart';

/// Centralised colour tokens for Kivo.
///
/// Cool neutrals keep channel artwork readable; iris marks focus and live TV.
/// Use the brightness-aware helpers for surfaces shared by both themes.
typedef Palette = ({Color text1, Color text2, Color border, Color surface});

abstract final class AppColors {
  /// Signal iris for focus and active state on dark surfaces.
  static const accent = Color(0xFFB7C2FF);
  static const accentBright = Color(0xFFD8DFFF);

  /// Deeper iris for contrast on light surfaces.
  static const lightAccent = Color(0xFF454E9B);
  static const lightAccentFocus = Color(0xFF39438F);

  // ── Legacy brand names → mapped onto the accent/neutrals so existing
  //    widgets keep compiling while picking up the new look. ─────────────────
  static const oceanDeepBlue = accent;
  static const goldenDriftwood = accent; // favourite star = accent

  static const oceanPrimary = accent;

  // ── Dark-mode neutrals ──────────────────────────────────────────────────────
  static const darkBackground = Color(0xFF0E0F12);
  static const darkSurface = Color(0xFF191B21);
  static const darkSurfaceVariant = Color(0xFF272A35);
  static const darkHeader = darkBackground;
  static const signalSurface = Color(0xFF20264D);
  static const darkBorder = Color(0xFF383C4B);
  static const darkOnSurface = Color(0xFFF4F5FC);
  static const darkOnSurfaceVariant = Color(0xFFB8BDCF);

  // Light-mode neutrals.
  static const lightBackground = Color(0xFFF3F5FC);
  static const lightSurface = Color(0xFFFFFFFF);
  static const lightHeader = lightBackground;
  static const lightSurfaceVariant = Color(0xFFE0E5F5);
  static const lightBorder = Color(0xFFB6BED4);
  static const lightOnSurface = Color(0xFF16192C);
  static const lightOnSurfaceVariant = Color(0xFF495169);

  // ── Semantic ────────────────────────────────────────────────────────────────
  /// Broadcast-red used for LIVE markers and errors.
  static const error = Color(0xFFE53935);
  static const success = Color(0xFF34D399);

  // ── UI component colours ─────────────────────────────────────────────────────
  static const favActive = accent;

  // ── Brightness-aware accent helpers ──────────────────────────────────────────
  // SINGLE source of truth for the accent + focus highlight, so "what is the
  // brand colour" and "what is selected" always read the same way in both modes.

  /// The brand accent for the current brightness.
  static Color primary(bool isDark) => isDark ? accent : lightAccent;

  /// Translucent accent fill (the design's `--kv-primary-sub`).
  static Color primarySub(bool isDark) =>
      (isDark ? accent : lightAccent).withValues(alpha: isDark ? 0.12 : 0.10);

  /// The D-pad focus highlight colour.
  static Color focus(bool isDark) => isDark ? accent : lightAccentFocus;

  /// Translucent accent fill for widgets that tint a background on focus.
  static Color focusFill(bool isDark) => focus(isDark).withValues(alpha: 0.16);

  // ── Palette bundle ────────────────────────────────────────────────────────
  // Widgets across the app were each hand-rolling the same five
  // `isDark ? darkX : lightX` ternaries for text/border/surface. [of] bundles
  // them so a widget reads `AppColors.of(isDark).text1` instead.
  static Palette of(bool isDark) => (
    text1: isDark ? darkOnSurface : lightOnSurface,
    text2: isDark ? darkOnSurfaceVariant : lightOnSurfaceVariant,
    border: isDark ? darkBorder : lightBorder,
    surface: isDark ? darkSurface : lightSurface,
  );
}
