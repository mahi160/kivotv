import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/channel_card.dart';
import '../../../core/widgets/focusable_tap.dart';
import '../../../models/channel.dart';

class ChannelListPanel extends StatelessWidget {
  const ChannelListPanel({
    super.key,
    required this.channels,
    required this.currentChannel,
    required this.initialFocusIndex,
    required this.loading,
    required this.scrollController,
    required this.onSelectChannel,
    required this.onToggleFavorite,
    required this.onItemFocused,
    required this.initialChannelFocusNode,
    required this.closeFocusNode,
    required this.onClose,
  });

  final List<Channel> channels;
  final Channel currentChannel;
  final int initialFocusIndex;
  final bool loading;
  final ScrollController scrollController;
  final ValueChanged<Channel> onSelectChannel;
  final ValueChanged<Channel> onToggleFavorite;
  final ValueChanged<int> onItemFocused;
  final FocusNode initialChannelFocusNode;
  final FocusNode closeFocusNode;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: AppSpacing.tvSidebarWidth,
      decoration: const BoxDecoration(
        color: AppColors.darkBackground,
        border: Border(left: BorderSide(color: AppColors.darkBorder)),
      ),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Channels', style: theme.textTheme.headlineMedium),
                        Text(
                          currentChannel.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  Semantics(
                    button: true,
                    child: FocusableTap(
                      focusNode: closeFocusNode,
                      onTap: onClose,
                      builder: (_, focused) => Container(
                        constraints: const BoxConstraints(minHeight: 48),
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.sm,
                        ),
                        decoration: BoxDecoration(
                          color: focused
                              ? AppColors.darkOnSurface
                              : AppColors.darkSurfaceVariant,
                          borderRadius: BorderRadius.circular(24),
                        ),
                        foregroundDecoration: focused
                            ? BoxDecoration(
                                borderRadius: BorderRadius.circular(24),
                                border: Border.all(
                                  color: AppColors.focus(false),
                                  width: AppSpacing.tvFocusWidth,
                                ),
                              )
                            : null,
                        child: Text(
                          'Close',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: focused
                                ? AppColors.darkBackground
                                : AppColors.darkOnSurface,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: channels.isEmpty
                  ? Center(
                      child: Text(
                        loading
                            ? 'Loading channels…'
                            : 'No channels available.',
                        style: theme.textTheme.bodyLarge,
                      ),
                    )
                  : ListView.builder(
                      controller: scrollController,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.xs,
                      ),
                      itemCount: channels.length,
                      itemExtent: AppSpacing.tvSidebarTile,
                      itemBuilder: (_, index) {
                        final channel = channels[index];
                        return _SidebarRow(
                          key: ValueKey(channel.url),
                          channel: channel,
                          isCurrent: channel.url == currentChannel.url,
                          focusNode: index == initialFocusIndex
                              ? initialChannelFocusNode
                              : null,
                          onTap: () => onSelectChannel(channel),
                          onFavourite: () => onToggleFavorite(channel),
                          onFocused: () => onItemFocused(index),
                        );
                      },
                    ),
            ),
            if (channels.isNotEmpty)
              Padding(
                padding: const EdgeInsets.all(AppSpacing.sm),
                child: Text(
                  'OK to watch. Menu to save or remove a favourite.',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SidebarRow extends StatelessWidget {
  const _SidebarRow({
    super.key,
    required this.channel,
    required this.isCurrent,
    required this.focusNode,
    required this.onTap,
    required this.onFavourite,
    required this.onFocused,
  });

  final Channel channel;
  final bool isCurrent;
  final FocusNode? focusNode;
  final VoidCallback onTap;
  final VoidCallback onFavourite;
  final VoidCallback onFocused;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final subtitle = isCurrent ? 'Now watching' : channel.group;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) {
        if (focused) onFocused();
      },
      child: Semantics(
        button: true,
        selected: isCurrent,
        child: FocusableTap(
          focusNode: focusNode,
          onTap: onTap,
          onMenu: onFavourite,
          builder: (_, focused) => Container(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
            decoration: BoxDecoration(
              color: focused
                  ? AppColors.darkOnSurface
                  : isCurrent
                  ? AppColors.darkSurface
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            ),
            foregroundDecoration: focused
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                    border: Border.all(
                      color: AppColors.focus(false),
                      width: AppSpacing.tvFocusWidth,
                    ),
                  )
                : null,
            child: Row(
              children: [
                ExcludeSemantics(
                  child: ChannelAvatar(
                    logoUrl: channel.logo,
                    name: channel.name,
                    size: 34,
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        channel.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: focused
                              ? AppColors.darkBackground
                              : AppColors.darkOnSurface,
                        ),
                      ),
                      if (subtitle != null && subtitle.isNotEmpty)
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: focused
                                ? AppColors.darkBackground
                                : AppColors.darkOnSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                if (channel.isFavorite)
                  Icon(
                    Icons.star_rounded,
                    size: 17,
                    color: focused
                        ? AppColors.darkBackground
                        : AppColors.accent,
                    semanticLabel: 'Favourite',
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
