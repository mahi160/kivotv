import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivo/core/theme/app_colors.dart';

void main() {
  group('Signal palette', () {
    test('iris is the single accent in both modes', () {
      expect(AppColors.primary(true), AppColors.accent);
      expect(AppColors.primary(false), AppColors.lightAccent);
      expect(AppColors.favActive, AppColors.accent);
      for (final isDark in [true, false]) {
        for (final color in [
          AppColors.primary(isDark),
          AppColors.focus(isDark),
        ]) {
          expect(HSLColor.fromColor(color).hue, inInclusiveRange(225, 250));
        }
      }
    });

    for (final isDark in [true, false]) {
      final mode = isDark ? 'dark' : 'light';
      test('TV text and focus contrast in $mode mode', () {
        final palette = AppColors.of(isDark);
        final surfaces = [
          isDark ? AppColors.darkBackground : AppColors.lightBackground,
          palette.surface,
          isDark ? AppColors.darkSurfaceVariant : AppColors.lightSurfaceVariant,
        ];

        for (final surface in surfaces) {
          expect(_contrast(palette.text1, surface), greaterThanOrEqualTo(4.5));
          expect(_contrast(palette.text2, surface), greaterThanOrEqualTo(4.5));
          expect(
            _contrast(AppColors.focus(isDark), surface),
            greaterThanOrEqualTo(3),
          );
        }
      });
    }

    test('error is distinctly red', () {
      final hue = HSLColor.fromColor(AppColors.error).hue;
      expect(hue >= 350 || hue <= 20, isTrue, reason: 'hue=$hue');
    });

    test('success is distinctly green', () {
      expect(
        HSLColor.fromColor(AppColors.success).hue,
        inInclusiveRange(120, 170),
      );
    });

    test('canvas is near-black and darker than the card surface', () {
      expect(AppColors.darkBackground.computeLuminance(), lessThan(0.02));
      expect(
        AppColors.darkBackground.computeLuminance(),
        lessThan(AppColors.darkSurface.computeLuminance()),
      );
    });

    test('lightBackground is lighter than darkBackground', () {
      expect(
        AppColors.lightBackground.computeLuminance(),
        greaterThan(AppColors.darkBackground.computeLuminance()),
      );
    });
  });
}

double _contrast(Color a, Color b) {
  final first = a.computeLuminance() + 0.05;
  final second = b.computeLuminance() + 0.05;
  return first > second ? first / second : second / first;
}
