import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/language.dart';
import '../../../models/channel.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/channel_logo.dart';
import '../../../core/widgets/remote_key.dart';
import '../playback_session.dart';

/// Passive status widgets shown over the video surface: buffering spinner,
/// stream-error panel, typed channel number and the auto-skip toast.

// ─────────────────────────────────────────────────────────────────────────────
//  Buffering indicator
// ─────────────────────────────────────────────────────────────────────────────

class BufferingIndicator extends StatelessWidget {
  const BufferingIndicator({super.key, required this.speedBytesPerSec});

  /// Live download speed in bytes/s. Listened to directly so speed updates
  /// repaint only the label, not the player screen.
  final ValueListenable<double> speedBytesPerSec;

  static String _speed(double v) => v < 1024 * 1024
      ? '${(v / 1024).toStringAsFixed(0)} KB/s'
      : '${(v / (1024 * 1024)).toStringAsFixed(1)} MB/s';

  @override
  Widget build(BuildContext context) {
    final c = KivoColors.of(context);
    return Center(
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: c.night,
          borderRadius: BorderRadius.circular(AppSpacing.radius),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: c.text, strokeWidth: 2.5),
            const SizedBox(height: AppSpacing.sm),
            ValueListenableBuilder<double>(
              valueListenable: speedBytesPerSec,
              builder: (context, speed, _) => Text(
                [
                  context.tr('Loading channel…', 'চ্যানেল আসছে…'),
                  if (speed > 0) _speed(speed),
                ].join('  '),
                style: Theme.of(context).textTheme.bodyLarge,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Stream error view
// ─────────────────────────────────────────────────────────────────────────────

class StreamErrorView extends StatelessWidget {
  const StreamErrorView({
    super.key,
    required this.channelName,
    required this.error,
  });

  final String channelName;
  final PlaybackError error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ColoredBox(
      color: KivoColors.of(context).night,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                BiLabel(
                  'Channel unavailable',
                  'চ্যানেলটি চলছে না',
                  style: theme.textTheme.headlineLarge,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  channelName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  switch (error) {
                    PlaybackError.channelUnavailable => context.tr(
                      'Press OK to try again or change channel.',
                      'আবার চেষ্টা করতে বা চ্যানেল বদলাতে OK চাপুন।',
                    ),
                    PlaybackError.noWorkingChannel => context.tr(
                      'No working channel found.',
                      'চলছে এমন কোনো চ্যানেল পাওয়া যায়নি।',
                    ),
                  },
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: AppSpacing.md),
                RemoteHintBar(
                  hints: [
                    RemoteHint(
                      const RemoteKey.label('OK'),
                      'Try again',
                      'আবার চেষ্টা',
                    ),
                    RemoteHint(
                      const RemoteKey.icon(AppIcons.upDown),
                      'Change channel',
                      'চ্যানেল বদলান',
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Channel number entry
// ─────────────────────────────────────────────────────────────────────────────

/// Big channel number shown while the user types digits on the remote.
class ChannelNumberEntry extends StatelessWidget {
  const ChannelNumberEntry({
    super.key,
    required this.digits,
    required this.channel,
  });

  final String digits;
  final Channel? channel;

  @override
  Widget build(BuildContext context) {
    final c = KivoColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
      decoration: BoxDecoration(
        color: c.night,
        borderRadius: BorderRadius.circular(AppSpacing.radius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            digits,
            style: TextStyle(
              color: c.text,
              fontSize: 44,
              fontWeight: FontWeight.w700,
              letterSpacing: 2,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          if (channel case final target?) ...[
            ExcludeSemantics(
              child: SizedBox(
                width: 48,
                child: LogoCard(logoUrl: target.logo, name: target.name),
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Flexible(
              child: Text(
                target.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: c.text,
                ),
              ),
            ),
          ] else
            Flexible(
              child: Text(
                context.tr('No channel $digits', 'চ্যানেল $digits নেই'),
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: c.text,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Auto-skip toast
// ─────────────────────────────────────────────────────────────────────────────

class AutoSkipToast extends StatelessWidget {
  const AutoSkipToast({super.key, required this.channelName});
  final String channelName;

  @override
  Widget build(BuildContext context) {
    final c = KivoColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      decoration: BoxDecoration(
        color: c.night,
        borderRadius: BorderRadius.circular(AppSpacing.radius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(AppIcons.skipNext, size: 16, color: c.muted),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              context.tr(
                'Skipped · $channelName unavailable',
                'বাদ দেওয়া হলো · $channelName চলছে না',
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(
                context,
              ).textTheme.bodyLarge?.copyWith(color: c.muted),
            ),
          ),
        ],
      ),
    );
  }
}
