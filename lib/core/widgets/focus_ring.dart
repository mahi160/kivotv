import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';

/// The one focus treatment: a thick ring just outside the item, in the
/// palette's focus colour. Painted, so it never shifts layout.
class FocusRing extends StatelessWidget {
  const FocusRing({
    super.key,
    required this.focused,
    required this.child,
    this.radius = AppSpacing.radius,
    this.gap = AppSpacing.focusGap,
  });

  final bool focused;
  final Widget child;
  final double radius;
  final double gap;

  @override
  Widget build(BuildContext context) => CustomPaint(
    foregroundPainter: focused
        ? _Ring(KivoColors.of(context).focus, radius, gap)
        : null,
    child: child,
  );
}

class _Ring extends CustomPainter {
  const _Ring(this.color, this.radius, this.gap);

  final Color color;
  final double radius;
  final double gap;

  @override
  void paint(Canvas canvas, Size size) {
    final outset = gap + AppSpacing.focusWidth / 2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        (Offset.zero & size).inflate(outset),
        Radius.circular(radius + outset),
      ),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = AppSpacing.focusWidth,
    );
  }

  @override
  bool shouldRepaint(_Ring old) =>
      old.color != color || old.radius != radius || old.gap != gap;
}
