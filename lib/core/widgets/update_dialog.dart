import 'package:flutter/material.dart';

import '../../services/app_updater.dart';
import '../language.dart';

/// Asks whether to install [release]; on confirm, downloads it with a
/// progress bar and hands off to Android's installer.
Future<void> showUpdateDialog(BuildContext context, AppRelease release) {
  return showDialog<void>(
    context: context,
    builder: (_) => _UpdateDialog(release: release),
  );
}

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog({required this.release});
  final AppRelease release;

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  double? _progress; // non-null while downloading
  String? _error;

  Future<void> _update() async {
    setState(() {
      _progress = 0;
      _error = null;
    });
    try {
      await AppUpdater.downloadAndInstall(
        widget.release,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _progress = null;
          _error = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final downloading = _progress != null;
    return AlertDialog(
      title: Text(
        context.tr(
          'Kivo ${widget.release.version} is available',
          'Kivo ${widget.release.version} এসেছে',
        ),
      ),
      content: downloading
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LinearProgressIndicator(value: _progress),
                const SizedBox(height: 12),
                Text(
                  '${context.tr('Downloading…', 'ডাউনলোড হচ্ছে…')} '
                  '${(_progress! * 100).round()}%',
                ),
              ],
            )
          : Text(
              _error == null
                  ? context.tr(
                      'Download and install the new version now?',
                      'নতুন সংস্করণ এখনই ডাউনলোড করে ইনস্টল করবেন?',
                    )
                  : '${context.tr('Update failed', 'আপডেট হয়নি')}: $_error',
            ),
      actions: downloading
          ? const []
          : [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(context.tr('Later', 'পরে')),
              ),
              FilledButton(
                autofocus: true, // D-pad lands on the primary action
                onPressed: _update,
                child: Text(
                  _error == null
                      ? context.tr('Update', 'আপডেট')
                      : context.tr('Retry', 'আবার চেষ্টা'),
                ),
              ),
            ],
    );
  }
}
