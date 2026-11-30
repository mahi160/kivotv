import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_theme.dart';

/// Passive status widgets shown over the video surface: buffering spinner,
/// stream-error panel, and the auto-skip toast.

// ─────────────────────────────────────────────────────────────────────────────
//  Buffering indicator
// ─────────────────────────────────────────────────────────────────────────────

class BufferingIndicator extends StatelessWidget {
  const BufferingIndicator({super.key, required this.speedBytesPerSec});

  /// Live download speed in bytes/s. Listened to directly so speed updates
  /// repaint only the label, not the player screen.
  final ValueListenable<double> speedBytesPerSec;

  static String _label(double v) {
    if (v <= 0) return 'Loading channel…';
    if (v < 1024 * 1024) return '${(v / 1024).toStringAsFixed(0)} KB/s';
    return '${(v / (1024 * 1024)).toStringAsFixed(1)} MB/s';
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: AppColors.darkBackground,
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(
              color: AppColors.accent,
              strokeWidth: 2.5,
            ),
            const SizedBox(height: AppSpacing.sm),
            ValueListenableBuilder<double>(
              valueListenable: speedBytesPerSec,
              builder: (context, speed, _) => Text(
                speed > 0
                    ? 'Loading channel…  ${_label(speed)}'
                    : _label(speed),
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
    required this.message,
  });

  final String channelName;
  final String message;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppColors.darkBackground,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Channel unavailable',
                  style: Theme.of(context).textTheme.headlineLarge,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  channelName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  message,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  'Press OK to retry, or Up or Down to change channel.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyLarge,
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
//  Auto-skip toast
// ─────────────────────────────────────────────────────────────────────────────

/// Big channel number shown while the user types digits on the remote.
class ChannelNumberEntry extends StatelessWidget {
  const ChannelNumberEntry({super.key, required this.digits});
  final String digits;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.darkBackground,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: AppColors.darkBorder),
      ),
      child: Text(
        digits,
        style: const TextStyle(
          fontFamily: AppTheme.fontFamily,
          color: Colors.white,
          fontSize: 44,
          fontWeight: FontWeight.w700,
          letterSpacing: 2,
        ),
      ),
    );
  }
}

class AutoSkipToast extends StatelessWidget {
  const AutoSkipToast({super.key, required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.darkBackground,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: AppColors.darkBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.skip_next_rounded, size: 16, color: Colors.white54),
          const SizedBox(width: 8),
          Text(
            message,
            style: const TextStyle(
              fontFamily: AppTheme.fontFamily,
              color: Colors.white70,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
