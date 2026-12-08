import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';

/// A floating video overlay with a bounded blur and a readable tint.
class GlassSurface extends StatelessWidget {
  const GlassSurface({super.key, required this.child});

  static const _corners = BorderRadius.all(
    Radius.circular(AppSpacing.glassRadius),
  );
  static final _blur = ImageFilter.blur(sigmaX: 10, sigmaY: 10);

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = KivoColors.of(context);
    final opaque = MediaQuery.highContrastOf(context);
    final tint = opaque ? colors.night : colors.night.withValues(alpha: 0.88);
    final surface = DecoratedBox(
      decoration: BoxDecoration(
        color: tint,
        borderRadius: _corners,
        border: Border.all(color: colors.text.withValues(alpha: 0.16)),
      ),
      child: child,
    );
    return opaque
        ? surface
        : ClipRRect(
            borderRadius: _corners,
            child: BackdropFilter(filter: _blur, child: surface),
          );
  }
}
