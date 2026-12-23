import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'http_get.dart';

/// A published release newer than the installed app.
class AppRelease {
  const AppRelease({required this.version, required this.apkUrl});
  final String version;
  final String apkUrl;
}

/// Self-update from the GitHub releases that `.github/workflows/release.yml`
/// publishes on every push to `prod` (one APK per ABI, tagged `v<version>`).
class AppUpdater {
  AppUpdater._();

  static const _latestUrl =
      'https://api.github.com/repos/mahi160/kivotv/releases/latest';
  static const _channel = MethodChannel('kivo/updater');

  /// Returns the latest release if it is newer than the installed version and
  /// has an APK for this device's ABI; null otherwise (including off-Android).
  static Future<AppRelease?> check() async {
    if (!Platform.isAndroid) return null;
    final client = HttpClient();
    try {
      final body = await httpGetString(
        client,
        Uri.parse(_latestUrl),
        userAgent: 'kivo-updater',
      );
      final info = await PackageInfo.fromPlatform();
      final abi = await _channel.invokeMethod<String>('abi');
      return pickRelease(
        jsonDecode(body) as Map<String, dynamic>,
        installedVersion: info.version,
        abi: abi ?? 'arm64-v8a',
      );
    } finally {
      client.close(force: true);
    }
  }

  /// Pure: picks the APK asset for [abi] from a GitHub release JSON when the
  /// release's tag is newer than [installedVersion].
  static AppRelease? pickRelease(
    Map<String, dynamic> release, {
    required String installedVersion,
    required String abi,
  }) {
    final tag = release['tag_name'] as String?;
    if (tag == null) return null;
    final version = tag.startsWith('v') ? tag.substring(1) : tag;
    if (!isNewer(version, installedVersion)) return null;
    final assets = (release['assets'] as List?) ?? const [];
    for (final a in assets.cast<Map<String, dynamic>>()) {
      if ((a['name'] as String? ?? '').endsWith('-$abi-release.apk')) {
        return AppRelease(
          version: version,
          apkUrl: a['browser_download_url'] as String,
        );
      }
    }
    return null;
  }

  /// Numeric dotted-version comparison: `1.10.0` > `1.9.2`.
  static bool isNewer(String candidate, String installed) {
    List<int> parse(String v) =>
        v.split('.').map((p) => int.tryParse(p) ?? 0).toList();
    final a = parse(candidate), b = parse(installed);
    for (var i = 0; i < a.length || i < b.length; i++) {
      final x = i < a.length ? a[i] : 0, y = i < b.length ? b[i] : 0;
      if (x != y) return x > y;
    }
    return false;
  }
}

/// One download of [release] into the app cache, ending in Android's package
/// installer, which shows its own confirmation screen. Installer failures are
/// [PlatformException]s coded `cancelled`, `storage` or `failed`.
class UpdateDownload {
  UpdateDownload(this.release, {this.timeout = const Duration(seconds: 30)});

  final AppRelease release;

  /// Longest wait to connect, to get the response, or between body chunks.
  final Duration timeout;

  final _client = HttpClient();
  bool _cancelled = false;

  /// Stops the download. The installer is not called after this returns; an
  /// install already handed to it is Android's to finish or abandon.
  void cancel() {
    _cancelled = true;
    _client.close(force: true);
  }

  /// False when cancelled first. [onProgress] gets 0 to 1 once per percent,
  /// and is never called when the server does not say how big the file is.
  /// After [onInstalling] the future waits for the installer's verdict, which
  /// may never come if the app is replaced or restarted.
  Future<bool> run({
    void Function(double progress)? onProgress,
    void Function()? onInstalling,
  }) async {
    File? partial;
    try {
      final cacheDir = await AppUpdater._channel.invokeMethod<String>(
        'cacheDir',
      );
      final request = await _client
          .getUrl(Uri.parse(release.apkUrl))
          .timeout(timeout);
      final response = await request.close().timeout(timeout);
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('HTTP ${response.statusCode}');
      }
      partial = File('$cacheDir/kivo-update.apk.part');
      final total = response.contentLength;
      var received = 0;
      var percent = -1;
      final sink = partial.openWrite();
      try {
        await for (final chunk in response.timeout(timeout)) {
          sink.add(chunk);
          received += chunk.length;
          if (total > 0 && received * 100 ~/ total > percent) {
            percent = received * 100 ~/ total;
            onProgress?.call(received / total);
          }
        }
      } finally {
        await sink.close();
      }
      if (_cancelled) return false;
      final apk = await partial.rename('$cacheDir/kivo-update.apk');
      // Last check: cancel() may have run while the file was renamed.
      if (_cancelled) return false;
      onInstalling?.call();
      await AppUpdater._channel.invokeMethod<void>('install', {
        'path': apk.path,
      });
      return true;
    } catch (_) {
      if (_cancelled) return false;
      rethrow;
    } finally {
      _client.close(force: true);
      if (partial != null && await partial.exists()) await partial.delete();
    }
  }
}
