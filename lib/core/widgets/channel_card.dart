import 'package:flutter/material.dart';

import '../../models/channel.dart';
import '../language.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import 'channel_logo.dart';
import 'app_icon.dart';
import 'focus_ring.dart';
import 'focusable_tap.dart';

/// A channel as a grid tile: logo card, then the channel number and favourite
/// star on their own line, then up to two lines of name. Focus scales the tile
/// slightly, rings the logo and colours the text.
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
          final meta = theme.textTheme.bodyMedium?.copyWith(
            color: focused ? c.focus : c.muted,
            fontFeatures: const [FontFeature.tabularFigures()],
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
                    // The tile's label already announces the number.
                    if (number case final n?)
                      ExcludeSemantics(child: Text('$n', style: meta)),
                    const Spacer(),
                    if (channel.isFavorite)
                      AppIcon(
                        AppIcons.star,
                        size: 12,
                        color: focused ? c.focus : c.muted,
                        semanticLabel: context.tr('Favourite', 'প্রিয়'),
                      ),
                  ],
                ),
                Text(
                  channel.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: name,
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Height of a [ChannelCard] that is [width] wide, including the number line
/// and two name lines at the current theme and text scale.
double channelCardHeight(BuildContext context, double width) {
  final text = Theme.of(context).textTheme;
  final scaler = MediaQuery.textScalerOf(context);
  double line(TextStyle? style) =>
      scaler.scale(style?.fontSize ?? 14) * (style?.height ?? 1.2);
  return width / AppSpacing.logoAspect +
      5 +
      line(text.bodyMedium) +
      2 * line(text.titleMedium) +
      2;
}
