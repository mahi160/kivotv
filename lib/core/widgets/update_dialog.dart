import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/app_updater.dart';
import '../../services/error_log.dart';
import '../language.dart';

/// Asks whether to install [release]; on confirm, downloads it with a
/// progress bar and hands off to Android's installer. Closing the dialog
/// cancels the download.
Future<void> showUpdateDialog(
  BuildContext context,
  AppRelease release, {
  UpdateDownload Function(AppRelease) createDownload = UpdateDownload.new,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) =>
        _UpdateDialog(release: release, createDownload: createDownload),
  );
}

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog({required this.release, required this.createDownload});

  final AppRelease release;
  final UpdateDownload Function(AppRelease) createDownload;

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  UpdateDownload? _download; // non-null while downloading
  double? _progress; // null until the server says how big the file is
  bool _installing = false; // handed to Android, awaiting its verdict
  Object? _error;

  @override
  void dispose() {
    _download?.cancel();
    super.dispose();
  }

  Future<void> _update() async {
    final download = widget.createDownload(widget.release);
    setState(() {
      _download = download;
      _progress = null;
      _installing = false;
      _error = null;
    });
    try {
      final installed = await download.run(
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
        onInstalling: () {
          if (mounted) setState(() => _installing = true);
        },
      );
      // A dialog already closing must not pop the screen underneath it.
      if (installed && mounted && ModalRoute.of(context)!.isCurrent) {
        Navigator.of(context).pop();
      }
    } catch (e, s) {
      ErrorLog.instance.record('Update failed', e, s);
      if (mounted) {
        setState(() {
          _download = null;
          _error = e;
        });
      }
    }
  }

  String _failure(BuildContext context, Object error) => switch (error) {
    PlatformException(code: 'cancelled') => context.tr(
      'The update was not installed.',
      'আপডেট ইনস্টল করা হয়নি।',
    ),
    PlatformException(code: 'storage') => context.tr(
      'Not enough storage to install the update.',
      'আপডেট ইনস্টল করার মতো জায়গা নেই।',
    ),
    PlatformException() => context.tr(
      'Android couldn’t install the update.',
      'Android আপডেটটি ইনস্টল করতে পারেনি।',
    ),
    _ => context.tr(
      'Couldn’t update. Check the network and try again.',
      'আপডেট হয়নি। নেটওয়ার্ক দেখে আবার চেষ্টা করুন।',
    ),
  };

  @override
  Widget build(BuildContext context) {
    final downloading = _download != null;
    final percent = _progress == null ? '' : ' ${(_progress! * 100).round()}%';
    return PopScope(
      // Cancel as the dialog is popped, not after its exit animation.
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _download?.cancel();
      },
      child: AlertDialog(
        scrollable: true,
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
                  LinearProgressIndicator(
                    value: _installing ? null : _progress,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _installing
                        ? context.tr(
                            'Waiting for Android to install…',
                            'Android ইনস্টল করছে…',
                          )
                        : '${context.tr('Downloading…', 'ডাউনলোড হচ্ছে…')}'
                              '$percent',
                  ),
                ],
              )
            : Text(
                switch (_error) {
                  final error? => _failure(context, error),
                  null => context.tr(
                    'Download and install the new version now?',
                    'নতুন সংস্করণ এখনই ডাউনলোড করে ইনস্টল করবেন?',
                  ),
                },
              ),
        actions: [
          // Keyed so each action is a new button that takes focus itself.
          TextButton(
            key: ValueKey(downloading),
            autofocus: downloading,
            onPressed: () => Navigator.of(context).pop(),
            child: Text(
              !downloading
                  ? context.tr('Later', 'পরে')
                  : _installing
                  ? context.tr('Close', 'বন্ধ করুন')
                  : context.tr('Cancel', 'বাতিল'),
            ),
          ),
          if (!downloading)
            FilledButton(
              autofocus: true, // D-pad lands on the primary action
              onPressed: _update,
              child: Text(
                _error != null
                    ? context.tr('Retry', 'আবার চেষ্টা')
                    : context.tr('Update', 'আপডেট'),
              ),
            ),
        ],
      ),
    );
  }
}
