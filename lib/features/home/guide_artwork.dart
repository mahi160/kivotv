import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

class ResumeSignal extends StatelessWidget {
  const ResumeSignal({super.key});

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 64,
    height: 44,
    child: CustomPaint(
      painter: _Waveform(
        AppColors.primary(Theme.of(context).brightness == Brightness.dark),
      ),
    ),
  );
}

class _Waveform extends CustomPainter {
  const _Waveform(this.ink);

  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    const samples = [.50, .50, .33, .67, .16, .84, .38, .56, .50, .50];
    final path = Path()..moveTo(0, size.height * samples.first);
    for (var i = 1; i < samples.length; i++) {
      path.lineTo(
        size.width * i / (samples.length - 1),
        size.height * samples[i],
      );
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = ink
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(_Waveform oldDelegate) => oldDelegate.ink != ink;
}
