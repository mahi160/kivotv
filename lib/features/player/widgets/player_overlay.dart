import 'package:flutter/material.dart';

import '../../../core/bangla.dart';
import '../../../core/language.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/channel_logo.dart';
import '../../../core/widgets/focus_ring.dart';
import '../../../core/widgets/focusable_tap.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/remote_key.dart';
import '../../../models/channel.dart';
import '../drift_tracker.dart';
import 'live_clock.dart';

/// Floating playback controls with the matching remote key on each button.
class PlayerOverlay extends StatelessWidget {
  const PlayerOverlay({
    super.key,
    required this.channel,
    this.providerName,
    required this.drift,
    required this.onSync,
    required this.channelNumber,
    required this.channelTotal,
    required this.playing,
    required this.initialPlaying,
    required this.onTogglePlayback,
    required this.onInteraction,
    required this.onBack,
    required this.onToggleList,
    required this.onToggleFavorite,
    required this.playFocusNode,
    required this.listFocusNode,
  });

  final Channel channel;
  final String? providerName;
  final DriftTracker drift;
  final VoidCallback onSync;
  /// The channel's one-based lineup number, when it is in the lineup.
  final int? channelNumber;
  final int channelTotal;
  final Stream<bool> playing;
  final bool initialPlaying;
  final VoidCallback onTogglePlayback;
  final VoidCallback onInteraction;
  final VoidCallback onBack;
  final VoidCallback onToggleList;
  final VoidCallback onToggleFavorite;
  final FocusNode playFocusNode;
  final FocusNode listFocusNode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = KivoColors.of(context);
    final source = [
      if (channel.group case final group? when group.isNotEmpty)
        context.tr(group, banglaGroups[group] ?? group),
      if (providerName case final name? when name.isNotEmpty) name,
      if (channelNumber != null)
        context.tr(
          'channel $channelNumber of $channelTotal',
          '$channelTotalটির মধ্যে $channelNumber নং চ্যানেল',
        ),
    ].join(', ');

    Widget button(
      RemoteKey Function(bool focused) glyph,
      String english,
      String bangla,
      VoidCallback callback, {
      FocusNode? focusNode,
      bool autofocus = false,
    }) => _DeckButton(
      glyph: glyph,
      english: english,
      bangla: bangla,
      focusNode: focusNode,
      autofocus: autofocus,
      onTap: () {
        onInteraction();
        callback();
      },
    );

    final now = Row(
      children: [
        SizedBox(
          width: 70,
          child: ExcludeSemantics(
            child: LogoCard(logoUrl: channel.logo, name: channel.name),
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
                style: theme.textTheme.displayLarge,
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: c.live,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 5),
                  BiLabel(
                    'Live',
                    'সরাসরি',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: c.text,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (source.isNotEmpty) ...[
                    const SizedBox(width: 12),
                    Flexible(
                      child: Text(
                        source,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ],
    );

    final controls = Row(
      children: [
        button(
          (f) => RemoteKey.icon(AppIcons.undo, inverted: f),
          'Back',
          'ফিরে যান',
          onBack,
        ),
        const SizedBox(width: AppSpacing.xs),
        StreamBuilder<bool>(
          stream: playing,
          initialData: initialPlaying,
          builder: (_, snapshot) {
            final isPlaying = snapshot.data == true;
            return button(
              (f) => RemoteKey.label('OK', inverted: f),
              isPlaying ? 'Pause' : 'Play',
              isPlaying ? 'থামান' : 'চালান',
              onTogglePlayback,
              focusNode: playFocusNode,
              autofocus: true,
            );
          },
        ),
        const SizedBox(width: AppSpacing.xs),
        // Scales down rather than overflowing on small screens.
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Row(
              children: [
                ListenableBuilder(
                  listenable: drift,
                  builder: (_, _) => drift.driftSec > 4
                      ? Padding(
                          padding: const EdgeInsets.only(right: AppSpacing.xs),
                          child: Semantics(
                            label: context.tr(
                              '${drift.driftSec.round()} seconds behind live',
                              'সরাসরি থেকে ${drift.driftSec.round()} সেকেন্ড পিছিয়ে',
                            ),
                            child: button(
                              (f) =>
                                  RemoteKey.icon(AppIcons.refresh, inverted: f),
                              'Go live',
                              'সরাসরিতে যান',
                              onSync,
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                button(
                  (f) => RemoteKey.icon(AppIcons.forward, inverted: f),
                  'Channels',
                  'সব চ্যানেল',
                  onToggleList,
                  focusNode: listFocusNode,
                ),
                const SizedBox(width: AppSpacing.xs),
                button(
                  (f) => RemoteKey.icon(
                    channel.isFavorite ? AppIcons.star : AppIcons.starOutline,
                    inverted: f,
                  ),
                  channel.isFavorite
                      ? 'Remove from favourites'
                      : 'Add to favourites',
                  channel.isFavorite ? 'প্রিয় থেকে সরান' : 'প্রিয়তে রাখুন',
                  onToggleFavorite,
                ),
              ],
            ),
          ),
        ),
      ],
    );

    // The full-screen key handler must not participate in directional focus.
    return FocusScope(
      child: Stack(
        children: [
          Positioned(
            top: AppSpacing.tvTop,
            right: AppSpacing.tvEdge,
            child: SafeArea(
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 5, 12, 2),
                decoration: BoxDecoration(
                  color: c.night,
                  borderRadius: BorderRadius.circular(AppSpacing.pill),
                ),
                child: const LiveClock(),
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              top: false,
              minimum: const EdgeInsets.fromLTRB(20, 0, 20, AppSpacing.sm),
              child: GlassSurface(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      now,
                      const SizedBox(height: AppSpacing.xs),
                      Align(
                        alignment: Alignment.centerRight,
                        child: _OverlayHintGlyphs(),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      controls,
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OverlayHintGlyphs extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final c = KivoColors.of(context);
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: c.muted,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppIcon(AppIcons.upDown, size: 16, color: c.muted),
        const SizedBox(width: 4),
        Text(context.tr('Change channel', 'চ্যানেল বদলান'), style: style),
        const SizedBox(width: AppSpacing.md),
        Text('0', style: style),
        const SizedBox(width: 4),
        Text(context.tr('Last channel', 'আগের চ্যানেল'), style: style),
      ],
    );
  }
}

class _DeckButton extends StatelessWidget {
  const _DeckButton({
    required this.glyph,
    required this.english,
    required this.bangla,
    required this.onTap,
    this.focusNode,
    this.autofocus = false,
  });

  final RemoteKey Function(bool focused) glyph;
  final String english;
  final String bangla;
  final VoidCallback onTap;
  final FocusNode? focusNode;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final c = KivoColors.of(context);
    final theme = Theme.of(context);
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      label: context.tr(english, bangla),
      onTap: onTap,
      child: FocusableTap(
        autofocus: autofocus,
        focusNode: focusNode,
        onTap: onTap,
        builder: (_, focused) => AnimatedScale(
          scale: focused ? 1.04 : 1,
          duration: still ? Duration.zero : const Duration(milliseconds: 150),
          child: FocusRing(
            focused: focused,
            radius: AppSpacing.pill,
            child: Container(
              height: 44,
              padding: const EdgeInsets.fromLTRB(8, 0, 14, 0),
              decoration: BoxDecoration(
                color: focused ? c.focus : c.panel,
                borderRadius: BorderRadius.circular(AppSpacing.pill),
              ),
              child: ExcludeSemantics(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    glyph(focused),
                    const SizedBox(width: AppSpacing.xs),
                    BiLabel(
                      english,
                      bangla,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: focused ? c.ink : c.text,
                      ),
                    ),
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
