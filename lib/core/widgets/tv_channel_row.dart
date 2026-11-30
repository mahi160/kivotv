import 'package:flutter/material.dart';

import '../../models/channel.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import 'channel_logo.dart';
import 'focusable_tap.dart';

String channelInitials(String name) => name
    .split(RegExp(r'\s+'))
    .where((word) => word.isNotEmpty)
    .take(2)
    .map((word) => word.characters.first)
    .join()
    .toUpperCase();

class TvChannelRow extends StatelessWidget {
  const TvChannelRow({
    super.key,
    required this.channel,
    required this.onOpen,
    this.autofocus = false,
    this.focusNode,
    this.subtitle,
  });

  final Channel channel;
  final VoidCallback onOpen;
  final bool autofocus;
  final FocusNode? focusNode;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final palette = AppColors.of(dark);
    final raised = dark
        ? AppColors.darkSurfaceVariant
        : AppColors.lightSurfaceVariant;
    final logo = channel.logo;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Semantics(
        button: true,
        child: FocusableTap(
          autofocus: autofocus,
          focusNode: focusNode,
          onTap: onOpen,
          builder: (_, focused) => Container(
            constraints: const BoxConstraints(minHeight: 58),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: AppSpacing.xs,
            ),
            decoration: BoxDecoration(
              color: focused ? raised : palette.surface,
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            ),
            foregroundDecoration: focused
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                    border: Border.all(
                      color: AppColors.focus(dark),
                      width: AppSpacing.tvFocusWidth,
                    ),
                  )
                : null,
            child: Row(
              children: [
                ExcludeSemantics(
                  child: logo != null && logo.isNotEmpty
                      ? ChannelLogo(logoUrl: logo, size: 36)
                      : SizedBox(
                          width: 36,
                          child: Text(
                            channelInitials(channel.name),
                            textAlign: TextAlign.center,
                            style: theme.textTheme.labelLarge,
                          ),
                        ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        channel.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                      if (subtitle case final detail?)
                        Text(
                          detail,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Icon(Icons.play_arrow_rounded, color: AppColors.primary(dark)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
