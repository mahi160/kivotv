import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/focusable_tap.dart';
import '../../../models/channel.dart';
import '../drift_tracker.dart';
import 'live_clock.dart';

/// Opaque control bars keep remote actions readable over any video frame.
class PlayerOverlay extends StatelessWidget {
  const PlayerOverlay({
    super.key,
    required this.channel,
    this.providerName,
    required this.drift,
    required this.onSync,
    required this.channelIndex,
    required this.channelTotal,
    required this.playing,
    required this.initialPlaying,
    required this.onTogglePlayback,
    required this.onPrevious,
    required this.onNext,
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
  final int channelIndex;
  final int channelTotal;
  final Stream<bool> playing;
  final bool initialPlaying;
  final VoidCallback onTogglePlayback;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onInteraction;
  final VoidCallback onBack;
  final VoidCallback onToggleList;
  final VoidCallback onToggleFavorite;
  final FocusNode playFocusNode;
  final FocusNode listFocusNode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final source = [
      if (channel.group case final group? when group.isNotEmpty) group,
      if (providerName case final name? when name.isNotEmpty) name,
      if (channelIndex >= 0 && channelTotal > 0)
        '${channelIndex + 1} of $channelTotal',
    ].join('  /  ');

    Widget action(
      IconData icon,
      String name,
      VoidCallback callback, {
      String? label,
      FocusNode? focusNode,
      bool filled = false,
      bool raised = false,
    }) => _PlayerAction(
      icon: icon,
      name: name,
      label: label,
      focusNode: focusNode,
      filled: filled,
      raised: raised,
      onTap: () {
        onInteraction();
        callback();
      },
    );

    final identity = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          channel.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.headlineLarge,
        ),
        const SizedBox(height: AppSpacing.xs),
        Row(
          children: [
            const Icon(Icons.circle, color: AppColors.accent, size: 8),
            const SizedBox(width: AppSpacing.xs),
            Text('Live', style: theme.textTheme.labelLarge),
            if (source.isNotEmpty) ...[
              const SizedBox(width: AppSpacing.sm),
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
    );

    Widget controls(double width) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: width,
          child: action(
            Icons.skip_previous_rounded,
            'Previous channel',
            onPrevious,
            label: 'Previous',
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        StreamBuilder<bool>(
          stream: playing,
          initialData: initialPlaying,
          builder: (_, snapshot) {
            final isPlaying = snapshot.data == true;
            final label = isPlaying ? 'Pause' : 'Play';
            return SizedBox(
              width: width,
              child: action(
                isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                label,
                onTogglePlayback,
                focusNode: playFocusNode,
                filled: true,
                label: label,
              ),
            );
          },
        ),
        const SizedBox(width: AppSpacing.xs),
        SizedBox(
          width: width,
          child: action(
            Icons.skip_next_rounded,
            'Next channel',
            onNext,
            label: 'Next',
          ),
        ),
      ],
    );

    final utilities = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        ListenableBuilder(
          listenable: drift,
          builder: (_, _) => drift.driftSec > 4
              ? Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                  child: action(
                    Icons.sync_rounded,
                    'Go live. ${drift.driftSec.round()} seconds behind.',
                    onSync,
                    label: 'Go live',
                  ),
                )
              : const SizedBox.shrink(),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 248),
          child: Row(
            children: [
              Expanded(
                flex: 6,
                child: action(
                  Icons.view_list_rounded,
                  'Channels',
                  onToggleList,
                  label: 'Channels',
                  raised: true,
                  focusNode: listFocusNode,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                flex: 5,
                child: action(
                  channel.isFavorite
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_border_rounded,
                  channel.isFavorite
                      ? 'Remove from favourites'
                      : 'Add to favourites',
                  onToggleFavorite,
                  label: channel.isFavorite ? 'Saved' : 'Save',
                ),
              ),
            ],
          ),
        ),
      ],
    );

    // The full-screen key handler must not participate in directional focus.
    return FocusScope(
      child: Stack(
        children: [
          Positioned(
            top: AppSpacing.tvEdgeSm,
            left: AppSpacing.tvEdgeSm,
            child: SafeArea(
              child: action(
                Icons.arrow_back_rounded,
                'Back',
                onBack,
                label: 'Back',
                raised: true,
              ),
            ),
          ),
          const Positioned(
            top: AppSpacing.tvEdgeSm,
            right: AppSpacing.tvEdgeSm,
            child: SafeArea(child: LiveClock()),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    Color(0xF20E0F12),
                    AppColors.darkBackground,
                  ],
                  stops: [0, .57, 1],
                ),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.tvEdgeSm,
                    AppSpacing.xxl,
                    AppSpacing.tvEdgeSm,
                    AppSpacing.md,
                  ),
                  child: LayoutBuilder(
                    builder: (_, constraints) {
                      final width = (constraints.maxWidth * .13)
                          .clamp(64.0, 136.0)
                          .floorToDouble();
                      // Matching side columns pin Play/Pause to the TV centre.
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(child: identity),
                          const SizedBox(width: AppSpacing.sm),
                          controls(width),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(child: utilities),
                        ],
                      );
                    },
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

class _PlayerAction extends StatelessWidget {
  const _PlayerAction({
    required this.icon,
    required this.name,
    required this.onTap,
    this.label,
    this.focusNode,
    this.filled = false,
    this.raised = false,
  });

  final IconData icon;
  final String name;
  final VoidCallback onTap;
  final String? label;
  final FocusNode? focusNode;
  final bool filled;
  final bool raised;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelLarge;
    return Semantics(
      button: true,
      label: name,
      onTap: onTap,
      child: FocusableTap(
        autofocus: filled,
        focusNode: focusNode,
        onTap: onTap,
        builder: (_, focused) {
          final ink = filled || focused
              ? AppColors.darkBackground
              : AppColors.darkOnSurface;
          final radius = BorderRadius.circular(28);
          return Container(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            padding: EdgeInsets.symmetric(
              horizontal: label == null ? 0 : AppSpacing.xs,
            ),
            decoration: BoxDecoration(
              color: filled || focused
                  ? AppColors.darkOnSurface
                  : raised
                  ? AppColors.darkSurfaceVariant
                  : Colors.transparent,
              borderRadius: radius,
            ),
            foregroundDecoration: focused
                ? BoxDecoration(
                    borderRadius: radius,
                    border: Border.all(
                      color: AppColors.focus(filled),
                      width: AppSpacing.tvFocusWidth,
                      strokeAlign: filled
                          ? BorderSide.strokeAlignOutside
                          : BorderSide.strokeAlignInside,
                    ),
                  )
                : null,
            child: ExcludeSemantics(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 24, color: ink),
                  if (label case final text?) ...[
                    const SizedBox(width: AppSpacing.xs),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(text, style: style?.copyWith(color: ink)),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
