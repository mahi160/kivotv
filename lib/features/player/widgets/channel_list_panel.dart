import 'package:flutter/material.dart';

import '../../../core/language.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/channel_logo.dart';
import '../../../core/widgets/focus_ring.dart';
import '../../../core/widgets/focusable_tap.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../models/channel.dart';

class ChannelListPanel extends StatelessWidget {
  const ChannelListPanel({
    super.key,
    required this.channels,
    required this.channelNumbers,
    required this.currentChannel,
    required this.showingAll,
    required this.onShowAll,
    required this.initialFocusIndex,
    required this.loading,
    required this.scrollController,
    required this.onSelectChannel,
    required this.onToggleFavorite,
    required this.onItemFocused,
    required this.initialChannelFocusNode,
    required this.allFocusNode,
  });

  final List<Channel> channels;
  final List<int?> channelNumbers;
  final Channel currentChannel;
  final bool showingAll;
  final VoidCallback onShowAll;
  final int initialFocusIndex;
  final bool loading;
  final ScrollController scrollController;
  final ValueChanged<Channel> onSelectChannel;
  final ValueChanged<Channel> onToggleFavorite;
  final ValueChanged<int> onItemFocused;
  final FocusNode initialChannelFocusNode;
  final FocusNode allFocusNode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: AppSpacing.tvSidebarWidth,
      child: GlassSurface(
        child: SafeArea(
          left: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md - AppSpacing.focusBleed,
              AppSpacing.tvTop,
              AppSpacing.md - AppSpacing.focusBleed,
              0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.focusBleed,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: BiLabel(
                          showingAll ? 'All channels' : 'Favourites',
                          showingAll ? 'সব চ্যানেল' : 'প্রিয়',
                          style: theme.textTheme.headlineMedium,
                        ),
                      ),
                      FocusableTap(
                        focusNode: allFocusNode,
                        onTap: onShowAll,
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.xs),
                          child: Text(
                            context.tr('All', 'সব'),
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Expanded(
                  child: channels.isEmpty
                      ? Center(
                          child: Text(
                            loading
                                ? context.tr(
                                    'Loading channels…',
                                    'চ্যানেল আসছে…',
                                  )
                                : context.tr(
                                    'No channels available.',
                                    'কোনো চ্যানেল নেই।',
                                  ),
                            style: theme.textTheme.bodyLarge,
                          ),
                        )
                      : ListView.builder(
                          controller: scrollController,
                          padding: const EdgeInsets.all(AppSpacing.focusBleed),
                          itemCount: channels.length,
                          itemExtent: AppSpacing.tvSidebarTile,
                          itemBuilder: (_, index) {
                            final channel = channels[index];
                            return _SidebarRow(
                              key: ValueKey(channel.url),
                              number: channelNumbers[index],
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
                const SizedBox(height: AppSpacing.md),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SidebarRow extends StatelessWidget {
  const _SidebarRow({
    super.key,
    required this.number,
    required this.channel,
    required this.isCurrent,
    required this.focusNode,
    required this.onTap,
    required this.onFavourite,
    required this.onFocused,
  });

  final int number;
  final Channel channel;
  final bool isCurrent;
  final FocusNode? focusNode;
  final VoidCallback onTap;
  final VoidCallback onFavourite;
  final VoidCallback onFocused;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = KivoColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xxs),
      child: Focus(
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
            builder: (_, focused) => FocusRing(
              focused: focused,
              gap: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                decoration: BoxDecoration(
                  color: focused ? c.panelHi : Colors.transparent,
                  borderRadius: BorderRadius.circular(AppSpacing.radius),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 26,
                      child: Text(
                        '$number',
                        textAlign: TextAlign.right,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const SizedBox(width: 11),
                    SizedBox(
                      width: 48,
                      child: ExcludeSemantics(
                        child: LogoCard(
                          logoUrl: channel.logo,
                          name: channel.name,
                        ),
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Text(
                        channel.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    if (channel.isFavorite)
                      Padding(
                        padding: const EdgeInsets.only(left: AppSpacing.xs),
                        child: AppIcon(
                          AppIcons.star,
                          size: 15,
                          color: c.muted,
                          semanticLabel: context.tr('Favourite', 'প্রিয়'),
                        ),
                      ),
                    if (isCurrent) ...[
                      const SizedBox(width: AppSpacing.xs),
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: c.live,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        context.tr('Playing', 'চলছে'),
                        style: theme.textTheme.bodyMedium,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
