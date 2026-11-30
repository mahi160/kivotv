import 'package:flutter/material.dart';

import '../../models/channel.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import 'channel_logo.dart';
import 'focusable_tap.dart';

/// A landscape station tile. Its shelf supplies the group name.
class ChannelCard extends StatelessWidget {
  const ChannelCard({
    super.key,
    required this.channel,
    required this.onTap,
    this.autofocus = false,
    this.focusNode,
  });

  final Channel channel;
  final VoidCallback onTap;
  final bool autofocus;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final palette = AppColors.of(dark);
    final focus = AppColors.focus(dark);
    final radius = BorderRadius.circular(AppSpacing.radiusLg);

    return Semantics(
      button: true,
      onTap: onTap,
      child: FocusableTap(
        autofocus: autofocus,
        focusNode: focusNode,
        onTap: onTap,
        builder: (_, focused) => Container(
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: focused
                ? (dark
                      ? AppColors.darkSurfaceVariant
                      : AppColors.lightSurfaceVariant)
                : palette.surface,
            borderRadius: radius,
          ),
          foregroundDecoration: focused
              ? BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(
                    color: focus,
                    width: AppSpacing.tvFocusWidth,
                  ),
                )
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ExcludeSemantics(
                    child: ChannelAvatar(
                      logoUrl: channel.logo,
                      name: channel.name,
                      size: 48,
                    ),
                  ),
                  const Spacer(),
                  if (channel.isFavorite)
                    Icon(
                      Icons.bookmark_rounded,
                      color: focus,
                      size: 20,
                      semanticLabel: 'Favourite',
                    ),
                ],
              ),
              const Spacer(),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      channel.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (focused) ...[
                    const SizedBox(width: AppSpacing.xxs),
                    ExcludeSemantics(
                      child: Icon(
                        Icons.play_arrow_rounded,
                        size: 20,
                        color: focus,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ChannelAvatar extends StatelessWidget {
  const ChannelAvatar({
    super.key,
    required this.logoUrl,
    required this.name,
    required this.size,
  });

  final String? logoUrl;
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final url = logoUrl;
    if (url != null && url.isNotEmpty) {
      return ChannelLogo(logoUrl: url, size: size, borderRadius: size * .2);
    }

    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: dark
            ? AppColors.darkSurfaceVariant
            : AppColors.lightSurfaceVariant,
        borderRadius: BorderRadius.circular(size * .2),
      ),
      child: Text(
        name.isEmpty ? '?' : name.characters.first.toUpperCase(),
        style: theme.textTheme.titleMedium?.copyWith(
          color: AppColors.primary(dark),
          fontSize: size * .4,
        ),
      ),
    );
  }
}
