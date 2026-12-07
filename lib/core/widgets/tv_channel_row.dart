import 'package:flutter/material.dart';

import '../../models/channel.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import 'channel_logo.dart';
import 'focus_ring.dart';
import 'focusable_tap.dart';

/// A channel as a list row: logo, name, optional detail line.
class TvChannelRow extends StatelessWidget {
  const TvChannelRow({
    super.key,
    required this.channel,
    required this.onOpen,
    this.autofocus = false,
    this.focusNode,
    this.subtitle,
    this.number,
  });

  final Channel channel;
  final VoidCallback onOpen;
  final bool autofocus;
  final FocusNode? focusNode;
  final String? subtitle;

  /// Position in the full lineup, as typed on the remote in the player.
  final int? number;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = KivoColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Semantics(
        button: true,
        child: FocusableTap(
          autofocus: autofocus,
          focusNode: focusNode,
          onTap: onOpen,
          builder: (_, focused) => FocusRing(
            focused: focused,
            child: Container(
              padding: const EdgeInsets.all(AppSpacing.xs),
              decoration: BoxDecoration(
                color: focused ? c.panelHi : c.panel,
                borderRadius: BorderRadius.circular(AppSpacing.radius),
              ),
              child: Row(
                children: [
                  if (number case final n?) ...[
                    Text(
                      '$n',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                  ],
                  ExcludeSemantics(
                    child: SizedBox(
                      width: 48,
                      child: LogoCard(
                        logoUrl: channel.logo,
                        name: channel.name,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          channel.name,
                          maxLines: 1,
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
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
