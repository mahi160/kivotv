import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Kivo's on-screen signal mark. The installed launcher artwork is unchanged.
class KivoLogo extends StatelessWidget {
  const KivoLogo({super.key, this.size = 48});

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(
      painter: _SignalMark(
        AppColors.primary(Theme.of(context).brightness == Brightness.dark),
      ),
    ),
  );
}

class _SignalMark extends CustomPainter {
  const _SignalMark(this.ink);

  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final paint = Paint()
      ..color = ink
      ..strokeWidth = s * .105
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 3; i++) {
      final y = s * (.25 + i * .25);
      canvas.drawLine(
        Offset(s * (.16 + i * .13), y),
        Offset(s * (.85 - i * .09), y - s * .08),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_SignalMark oldDelegate) => oldDelegate.ink != ink;
}
