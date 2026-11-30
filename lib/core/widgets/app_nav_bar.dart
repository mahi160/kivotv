import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';
import 'kivo_logo.dart';
import 'tv_button.dart';

class AppNavBar extends StatelessWidget {
  const AppNavBar({
    super.key,
    required this.searchFocusNode,
    required this.settingsFocusNode,
    required this.onOpenMenu,
    required this.onSearch,
  });

  final FocusNode searchFocusNode;
  final FocusNode settingsFocusNode;
  final VoidCallback onOpenMenu;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const KivoLogo(size: 36),
      const SizedBox(width: AppSpacing.xs),
      Text('Kivo', style: Theme.of(context).textTheme.headlineMedium),
      const Spacer(),
      TvButton(
        navigation: true,
        focusNode: searchFocusNode,
        onTap: onSearch,
        child: const Text('Search'),
      ),
      const SizedBox(width: AppSpacing.xs),
      TvButton(
        navigation: true,
        focusNode: settingsFocusNode,
        onTap: onOpenMenu,
        child: const Text('Settings'),
      ),
    ],
  );
}
