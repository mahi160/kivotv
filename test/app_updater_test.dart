import 'package:flutter_test/flutter_test.dart';
import 'package:kivo/services/app_updater.dart';

void main() {
  group('AppUpdater.isNewer', () {
    test('compares numerically, not lexically', () {
      expect(AppUpdater.isNewer('1.10.0', '1.9.2'), isTrue);
      expect(AppUpdater.isNewer('1.1.0', '1.0.0'), isTrue);
      expect(AppUpdater.isNewer('1.0.0', '1.0.0'), isFalse);
      expect(AppUpdater.isNewer('1.0.0', '1.1.0'), isFalse);
      expect(AppUpdater.isNewer('1.1', '1.0.9'), isTrue);
    });
  });

  group('AppUpdater.pickRelease', () {
    Map<String, dynamic> release(String tag) => {
          'tag_name': tag,
          'assets': [
            for (final abi in ['arm64-v8a', 'armeabi-v7a'])
              {
                'name': 'kivo-${tag.substring(1)}-$abi-release.apk',
                'browser_download_url': 'https://dl/$abi.apk',
              },
          ],
        };

    test('picks the asset for the device ABI when newer', () {
      final r = AppUpdater.pickRelease(
        release('v1.1.0'),
        installedVersion: '1.0.0',
        abi: 'armeabi-v7a',
      );
      expect(r?.version, '1.1.0');
      expect(r?.apkUrl, 'https://dl/armeabi-v7a.apk');
    });

    test('null when already up to date', () {
      expect(
        AppUpdater.pickRelease(
          release('v1.1.0'),
          installedVersion: '1.1.0',
          abi: 'arm64-v8a',
        ),
        isNull,
      );
    });

    test('null when no asset matches the ABI', () {
      expect(
        AppUpdater.pickRelease(
          release('v2.0.0'),
          installedVersion: '1.0.0',
          abi: 'x86_64',
        ),
        isNull,
      );
    });
  });
}
