import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivo/services/app_updater.dart';

void main() {
  group('UpdateDownload', () {
    const apk = 'a fixture package that is long enough to arrive in two parts';
    const channel = MethodChannel('kivo/updater');
    late Directory cache;
    late HttpServer server;
    late List<String> installed;
    late Future<void> Function(HttpResponse) serve;

    File file(String name) => File('${cache.path}/$name');

    UpdateDownload download({Duration? timeout}) => UpdateDownload(
      AppRelease(
        version: '2.0.0',
        apkUrl: 'http://127.0.0.1:${server.port}/kivo.apk',
      ),
      timeout: timeout ?? const Duration(seconds: 5),
    );

    /// Sends half the package, then waits for [rest].
    Future<void> Function(HttpResponse) half(Future<void> rest) =>
        (response) async {
          response.bufferOutput = false;
          response.contentLength = apk.length;
          response.write(apk.substring(0, apk.length ~/ 2));
          await response.flush();
          await rest;
          response.write(apk.substring(apk.length ~/ 2));
          await response.close();
        };

    Future<void> whole(HttpResponse response) async {
      response.contentLength = apk.length;
      response.write(apk);
      await response.close();
    }

    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      HttpOverrides.global = null;
      cache = await Directory.systemTemp.createTemp('kivo-update');
      installed = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'cacheDir') return cache.path;
            final path = (call.arguments as Map)['path'] as String;
            installed.add(await File(path).readAsString());
            return null;
          });
      serve = whole;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        try {
          await serve(request.response);
        } on IOException {
          // The client hung up, as a cancelled download does.
        }
      });
    });

    tearDown(() async {
      await server.close(force: true);
      await cache.delete(recursive: true);
    });

    test('installs the whole package once, ignoring a stale partial', () async {
      await file('kivo-update.apk.part').writeAsString('stale junk' * 20);
      final progress = <double>[];
      expect(await download().run(onProgress: progress.add), isTrue);
      expect(installed, [apk]);
      expect(progress.last, 1);
      expect(progress.toSet().length, progress.length);
      expect(await file('kivo-update.apk.part').exists(), isFalse);
    });

    test('cancelling midway installs nothing and leaves no partial', () async {
      final never = Completer<void>();
      serve = half(never.future);
      final operation = download();
      final started = Completer<void>();
      final result = operation.run(
        onProgress: (_) {
          if (!started.isCompleted) started.complete();
        },
      );
      await Future.any([started.future, result]);
      expect(started.isCompleted, isTrue);
      operation.cancel();
      expect(await result, isFalse);
      expect(installed, isEmpty);
      expect(await cache.list().toList(), isEmpty);
    });

    test('cancelling as the last bytes arrive installs nothing', () async {
      final operation = download();
      final result = operation.run(
        onProgress: (value) {
          if (value == 1) operation.cancel();
        },
      );
      expect(await result, isFalse);
      expect(installed, isEmpty);
      expect(await cache.list().toList(), isEmpty);
    });

    for (final (name, handler) in [
      ('headers never arrive', (HttpResponse _) => Completer<void>().future),
      ('the body stalls', null),
    ]) {
      test('fails when $name', () async {
        serve = handler ?? half(Completer<void>().future);
        await expectLater(
          download(timeout: const Duration(milliseconds: 300)).run(),
          throwsA(isA<TimeoutException>()),
        );
        expect(installed, isEmpty);
        expect(await cache.list().toList(), isEmpty);
      });
    }

    test('an unknown length reports no percentage and still installs', () async {
      serve = (response) async {
        response.write(apk);
        await response.close();
      };
      final progress = <double>[];
      expect(await download().run(onProgress: progress.add), isTrue);
      expect(progress, isEmpty);
      expect(installed, [apk]);
    });

    test('an installer failure reaches the caller', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'cacheDir') return cache.path;
            throw PlatformException(code: 'cancelled');
          });
      var installing = false;
      await expectLater(
        download().run(onInstalling: () => installing = true),
        throwsA(
          isA<PlatformException>().having((e) => e.code, 'code', 'cancelled'),
        ),
      );
      expect(installing, isTrue);
    });

    test('a failed download can be retried', () async {
      serve = (response) async {
        response.statusCode = HttpStatus.internalServerError;
        await response.close();
      };
      await expectLater(download().run(), throwsA(isA<HttpException>()));
      serve = whole;
      expect(await download().run(), isTrue);
      expect(installed, [apk]);
    });
  });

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
