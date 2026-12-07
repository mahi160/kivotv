import 'package:flutter/material.dart';

import '../../models/channel.dart';
import '../language.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import 'channel_logo.dart';
import 'app_icon.dart';
import 'focus_ring.dart';
import 'focusable_tap.dart';

/// A channel as a grid tile: logo card with the channel number and name
/// below. Focus scales the tile slightly, rings the logo and colours the name.
class ChannelCard extends StatelessWidget {
  const ChannelCard({
    super.key,
    required this.channel,
    required this.onTap,
    this.number,
    this.autofocus = false,
    this.focusNode,
  });

  final Channel channel;
  final VoidCallback onTap;

  /// Position in the full lineup, as typed on the remote in the player.
  final int? number;
  final bool autofocus;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = KivoColors.of(context);
    final still = MediaQuery.disableAnimationsOf(context);

    return Semantics(
      button: true,
      label: number == null
          ? null
          : context.tr('Channel $number', 'চ্যানেল $number'),
      child: FocusableTap(
        autofocus: autofocus,
        focusNode: focusNode,
        onTap: onTap,
        builder: (_, focused) {
          final name = theme.textTheme.titleMedium?.copyWith(
            color: focused ? c.focus : c.text,
          );
          return AnimatedScale(
            scale: focused ? 1.05 : 1,
            duration: still ? Duration.zero : const Duration(milliseconds: 150),
            curve: Curves.easeOut,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                FocusRing(
                  focused: focused,
                  child: ExcludeSemantics(
                    child: LogoCard(logoUrl: channel.logo, name: channel.name),
                  ),
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    if (number case final n?) ...[
                      Text(
                        '$n',
                        style: name?.copyWith(
                          fontWeight: FontWeight.w500,
                          color: focused ? c.focus : c.muted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(width: 5),
                    ],
                    Expanded(
                      child: Text(
                        channel.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: name,
                      ),
                    ),
                    if (channel.isFavorite)
                      AppIcon(
                        AppIcons.star,
                        size: 14,
                        color: focused ? c.focus : c.muted,
                        semanticLabel: context.tr('Favourite', 'প্রিয়'),
                      ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Height of a [ChannelCard] that is [width] wide, including the name line at
/// the current theme and text scale.
double channelCardHeight(BuildContext context, double width) {
  final style = Theme.of(context).textTheme.titleMedium;
  final fontSize = style?.fontSize ?? 14;
  final line =
      MediaQuery.textScalerOf(context).scale(fontSize) * (style?.height ?? 1.2);
  return width / AppSpacing.logoAspect + 5 + line + 2;
}
