import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivo/core/language.dart';
import 'package:kivo/core/theme/app_theme.dart';
import 'package:kivo/core/widgets/update_dialog.dart';
import 'package:kivo/services/app_updater.dart';

import 'support/large_text.dart';

const _release = AppRelease(version: '2.0.0', apkUrl: 'https://dl/kivo.apk');

void main() {
  testWidgets('Back during a download cancels it and stays on the screen', (
    tester,
  ) async {
    final downloads = await _openDialog(tester);
    await _ok(tester);
    expect(find.text('Downloading…'), findsOneWidget);
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      isNull,
    );
    downloads.single.onProgress!(0.4);
    await tester.pump();
    expect(find.text('Downloading… 40%'), findsOneWidget);

    await tester.binding.handlePopRoute();
    expect(downloads.single.cancelled, isTrue); // Before the exit animation.
    // A late finish must not pop the screen underneath.
    downloads.single.result.complete(true);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Guide'), findsOneWidget);
  });

  testWidgets('Cancel stops the download', (tester) async {
    final downloads = await _openDialog(tester);
    await _ok(tester);
    await _ok(tester); // Cancel holds focus while downloading.
    expect(downloads.single.cancelled, isTrue);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('a failure shows a safe message and Retry downloads again', (
    tester,
  ) async {
    final downloads = await _openDialog(tester);
    await _ok(tester);
    downloads.single.result.completeError(StateError('secret host detail'));
    await tester.pumpAndSettle();
    expect(find.textContaining('secret'), findsNothing);
    expect(
      find.text('Couldn’t update. Check the network and try again.'),
      findsOneWidget,
    );
    await _ok(tester);
    expect(downloads, hasLength(2));
    downloads.last.result.complete(true);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Guide'), findsOneWidget);
  });

  for (final (code, message) in [
    ('cancelled', 'The update was not installed.'),
    ('storage', 'Not enough storage to install the update.'),
    ('failed', 'Android couldn’t install the update.'),
  ]) {
    testWidgets('an installer "$code" outcome is shown with Retry', (
      tester,
    ) async {
      final downloads = await _openDialog(tester);
      await _ok(tester);
      downloads.single.onInstalling!();
      await tester.pump();
      expect(find.text('Waiting for Android to install…'), findsOneWidget);
      expect(find.text('Close'), findsOneWidget);
      downloads.single.result.completeError(PlatformException(code: code));
      await tester.pumpAndSettle();
      expect(find.text(message), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });
  }

  for (final language in AppLanguage.values) {
    testWidgets('the dialog fits ${language.name} text at 1.5', (tester) async {
      await tester.runAsync(loadKivoFont);
      useTextScale(tester, 1.5);
      final downloads = await _openDialog(tester, language: language);
      expect(tester.takeException(), isNull);
      await _ok(tester);
      downloads.single.result.completeError(StateError('fixture'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(clippedText(tester), isEmpty);
    });
  }
}

class _FakeDownload implements UpdateDownload {
  final result = Completer<bool>();
  void Function(double progress)? onProgress;
  void Function()? onInstalling;
  bool cancelled = false;

  @override
  AppRelease get release => _release;

  @override
  Duration get timeout => Duration.zero;

  @override
  Future<bool> run({
    void Function(double progress)? onProgress,
    void Function()? onInstalling,
  }) {
    this.onProgress = onProgress;
    this.onInstalling = onInstalling;
    return result.future;
  }

  @override
  void cancel() => cancelled = true;
}

Future<List<_FakeDownload>> _openDialog(
  WidgetTester tester, {
  AppLanguage language = AppLanguage.english,
}) async {
  await tester.binding.setSurfaceSize(const Size(800, 450));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final downloads = <_FakeDownload>[];
  await tester.pumpWidget(
    LanguageScope(
      language: language,
      child: MaterialApp(
        theme: AppTheme.dark(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              autofocus: true,
              onPressed: () => showUpdateDialog(
                context,
                _release,
                createDownload: (_) {
                  final download = _FakeDownload();
                  downloads.add(download);
                  return download;
                },
              ),
              child: const Text('Guide'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.sendKeyEvent(LogicalKeyboardKey.select);
  await tester.pumpAndSettle();
  return downloads;
}

/// An indeterminate progress bar never settles, so pump a fixed time.
Future<void> _ok(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.select);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}
