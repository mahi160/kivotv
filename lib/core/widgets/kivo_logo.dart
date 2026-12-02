import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

/// The hand-lettered Kivo wordmark. The installed launcher artwork is unchanged.
class KivoLogo extends StatelessWidget {
  const KivoLogo({super.key, this.size = 30});

  final double size;

  @override
  Widget build(BuildContext context) => Text(
    'Kivo',
    semanticsLabel: 'Kivo',
    style: TextStyle(
      fontFamily: AppTheme.wordmarkFamily,
      fontSize: size,
      height: 1.1,
      color: KivoColors.of(context).focus,
    ),
  );
}
