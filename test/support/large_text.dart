import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivo/core/theme/app_theme.dart';

const largeTextScales = [1.3, 1.5];

/// Real glyph metrics: whether enlarged text fits depends on them.
Future<void> loadKivoFont() async {
  final font = FontLoader(AppTheme.fontFamily);
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    font.addFont(rootBundle.load('assets/fonts/HindSiliguri-$weight.ttf'));
  }
  await font.load();
}

void useTextScale(WidgetTester tester, double scale) {
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

/// Text squeezed into less height than it needs. Unlike a flex overflow this
/// clips silently.
List<String> clippedText(WidgetTester tester) => [
  for (final paragraph in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  ))
    if (paragraph.getMinIntrinsicHeight(paragraph.size.width) >
        paragraph.size.height + 0.5)
      paragraph.text.toPlainText(),
];
