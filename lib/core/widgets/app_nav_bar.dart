import 'package:flutter/material.dart';

import '../../features/player/widgets/live_clock.dart';
import '../theme/app_spacing.dart';
import 'app_icon.dart';
import 'kivo_logo.dart';
import 'remote_key.dart';
import 'tv_button.dart';

/// Home top bar: wordmark, Search, Settings and the time.
class AppNavBar extends StatelessWidget {
  const AppNavBar({
    super.key,
    required this.searchFocusNode,
    required this.settingsFocusNode,
    required this.onSettings,
    required this.onSearch,
  });

  final FocusNode searchFocusNode;
  final FocusNode settingsFocusNode;
  final VoidCallback onSettings;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const KivoLogo(),
      const Spacer(),
      TvButton(
        focusNode: searchFocusNode,
        radius: AppSpacing.buttonHeight / 2,
        onTap: onSearch,
        icon: AppIcons.search,
        child: const BiLabel('Search', 'খুঁজুন'),
      ),
      const SizedBox(width: AppSpacing.xs),
      TvButton(
        focusNode: settingsFocusNode,
        radius: AppSpacing.buttonHeight / 2,
        onTap: onSettings,
        icon: AppIcons.settings,
        child: const BiLabel('Settings', 'সেটিংস'),
      ),
      const SizedBox(width: AppSpacing.md),
      const LiveClock(),
    ],
  );
}
