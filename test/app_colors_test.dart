import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivo/core/theme/app_colors.dart';
import 'package:kivo/core/theme/app_theme.dart';

void main() {
  for (final palette in KivoPalette.values) {
    for (final brightness in Brightness.values) {
      final c = palette.colors(brightness);
      group('${palette.label} ${brightness.name}', () {
        test('text is readable on every surface', () {
          for (final surface in [c.night, c.panel, c.panelHi]) {
            expect(_contrast(c.text, surface), greaterThanOrEqualTo(7));
            expect(_contrast(c.muted, surface), greaterThanOrEqualTo(4.5));
          }
        });

        test('focus stands out from every surface', () {
          for (final surface in [c.night, c.panel, c.panelHi]) {
            expect(_contrast(c.focus, surface), greaterThanOrEqualTo(3));
          }
        });

        test('labels on a focus fill are readable', () {
          expect(_contrast(c.ink, c.focus), greaterThanOrEqualTo(4.5));
        });

        test('primary buttons (ink on text) are readable', () {
          expect(_contrast(c.ink, c.text), greaterThanOrEqualTo(4.5));
        });

        test('live is distinctly red', () {
          final hue = HSLColor.fromColor(c.live).hue;
          expect(hue >= 350 || hue <= 15, isTrue, reason: 'hue=$hue');
        });
      });
    }
  }

  test('theme carries the palette for the requested mode', () {
    final dark = AppTheme.dark(KivoPalette.jamun);
    expect(dark.brightness, Brightness.dark);
    expect(dark.extension<KivoColors>()?.focus, KivoPalette.jamun.dark.focus);
    final light = AppTheme.light(KivoPalette.pukur);
    expect(light.extension<KivoColors>()?.night, KivoPalette.pukur.light.night);
  });
}

double _contrast(Color a, Color b) {
  final first = a.computeLuminance() + 0.05;
  final second = b.computeLuminance() + 0.05;
  return first > second ? first / second : second / first;
}
