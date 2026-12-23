import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivo/core/db/database_service.dart';
import 'package:kivo/core/language.dart';
import 'package:kivo/core/theme/app_colors.dart';
import 'package:kivo/core/theme/app_spacing.dart';
import 'package:kivo/core/theme/app_theme.dart';
import 'package:kivo/core/widgets/focus_ring.dart';
import 'package:kivo/core/widgets/focusable_tap.dart';
import 'package:kivo/core/widgets/tv_button.dart';
import 'package:kivo/features/settings/settings_screen.dart';
import 'package:kivo/providers/dashboard_provider.dart';
import 'package:kivo/providers/language_provider.dart';
import 'package:kivo/providers/palette_provider.dart';
import 'package:kivo/providers/repository_provider.dart';
import 'package:kivo/services/playlist_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/large_text.dart';

void main() {
  late Directory cacheDirectory;
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    cacheDirectory = Directory.systemTemp.createTempSync('kivo-settings-');
  });
  tearDownAll(() => cacheDirectory.deleteSync(recursive: true));
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final size in [
    const Size(800, 450),
    const Size(960, 540),
    const Size(1280, 720),
  ]) {
    for (final palette in KivoPalette.values) {
      for (final brightness in Brightness.values) {
        final colors = palette.colors(brightness);
        final label = '${palette.label} ${brightness.name} at $size';

        for (final language in AppLanguage.values) {
          testWidgets('$label / ${language.name}: palette names fit on OK', (
            tester,
          ) async {
            await _mountSettings(tester, palette, brightness, size, language: language);
            final bangla = language == AppLanguage.bangla;
            String name(KivoPalette option) =>
                bangla ? option.bangla : option.label;
            Finder card(KivoPalette option) => find.bySemanticsLabel(
              bangla ? '${name(option)} রঙের থিম' : '${name(option)} colour theme',
            );

            List<Rect> checkCards(KivoPalette selected) {
              final labels = <Rect>[];
              for (final option in KivoPalette.values) {
                expect(
                  tester.getSemantics(card(option)),
                  isSemantics(isButton: true, isSelected: option == selected),
                );
                final text = find.text(name(option)).hitTestable();
                expect(text, findsOneWidget);
                final paragraph = tester.renderObject<RenderParagraph>(text);
                expect(
                  paragraph.size.width,
                  greaterThanOrEqualTo(paragraph.getMaxIntrinsicWidth(0)),
                  reason: '${name(option)} must not wrap or clip',
                );
                labels.add(tester.getRect(text));
              }
              return labels;
            }

            expect(tester.takeException(), isNull);
            checkCards(palette);
            await _down(tester);
            var next = KivoPalette.values.singleWhere(
              (option) => Focus.of(tester.element(find.text(name(option))))
                  .hasPrimaryFocus,
            );
            if (next == palette) {
              final atEnd = palette == KivoPalette.values.last;
              next = KivoPalette.values[palette.index + (atEnd ? -1 : 1)];
              await _press(tester, atEnd
                  ? LogicalKeyboardKey.arrowLeft
                  : LogicalKeyboardKey.arrowRight);
            }
            final before = checkCards(palette);
            final focus = FocusManager.instance.primaryFocus;
            await tester.sendKeyEvent(LogicalKeyboardKey.select);
            await tester.pumpAndSettle();
            expect(checkCards(next), before);
            expect(FocusManager.instance.primaryFocus, same(focus));
            expect(tester.takeException(), isNull);
          });
        }

        testWidgets('$label: details panel follows D-pad focus and fits', (
          tester,
        ) async {
          await _mountSettings(tester, palette, brightness, size);
          await _expectDetailsTraversal(tester, AppLanguage.english);
        });

        testWidgets('$label: Audio sync buttons are edged at rest', (
          tester,
        ) async {
          await _mountSettings(tester, palette, brightness, size);
          final earlier = find.text('Sound earlier').hitTestable();
          final later = find.text('Sound later').hitTestable();
          await _downTo(tester, () => [earlier, later].any(
            (label) => label.evaluate().isNotEmpty &&
                Focus.of(tester.element(label)).hasPrimaryFocus,
          ), 'Audio sync');
          expect(earlier, findsOneWidget);
          expect(later, findsOneWidget);
          await _press(tester, LogicalKeyboardKey.arrowUp);
          for (final label in [earlier, later]) {
            expect(label, findsOneWidget);
            final element = tester.element(label);
            final active = KivoColors.of(element);
            expect(active, colors);
            final button = find.ancestor(of: label, matching: find.byType(TvButton));
            final ring = tester.widget<FocusRing>(find.descendant(
              of: button,
              matching: find.byType(FocusRing),
            ));
            expect(ring.focused, isFalse);
            final box = (ring.child as Container).decoration! as BoxDecoration;
            final edge = (box.border as Border?)?.top.color ?? box.color!;
            expect(_contrast(edge, active.panel), greaterThanOrEqualTo(3));
          }
        });

        testWidgets('$label: switch is visible both On and Off', (
          tester,
        ) async {
          await _mountSettings(tester, palette, brightness, size);
          final sort = find.text('Sort A to Z').hitTestable();
          await _downTo(tester, () => sort.evaluate().isNotEmpty &&
              Focus.of(tester.element(sort)).hasPrimaryFocus, 'Sort A to Z');
          final active = KivoColors.of(tester.element(sort));
          expect(active, colors);
          _expectSwitchVisible(tester, 'Sort A to Z', active, on: true);
          await _press(tester, LogicalKeyboardKey.select);
          _expectSwitchVisible(tester, 'Sort A to Z', active, on: false);
        });
      }
    }
  }

  for (final scale in largeTextScales) {
    for (final language in AppLanguage.values) {
      for (final size in [const Size(800, 450), const Size(960, 540)]) {
        testWidgets(
          'every setting fits ${language.name} text at $scale, ${size.width}',
          (tester) async {
            await tester.runAsync(loadKivoFont);
            useTextScale(tester, scale);
            await _mountSettings(
              tester,
              KivoPalette.paan,
              Brightness.dark,
              size,
              language: language,
              seed: (db) => db.upsertPlaylist(
                name: 'A source with a very long name for a narrow row',
                url: 'https://tv.example/playlist',
              ),
            );
            // The scale reaches the widgets: nothing above clamps it here.
            expect(
              MediaQuery.textScalerOf(
                tester.element(find.byType(SettingsScreen)),
              ).scale(10),
              10 * scale,
            );
            final visited = <FocusNode>{};
            for (var i = 0; i < 20; i++) {
              expect(tester.takeException(), isNull);
              expect(clippedText(tester), isEmpty);
              visited.add(FocusManager.instance.primaryFocus!);
              await _down(tester);
            }
            expect(visited.length, greaterThan(5));
          },
        );
      }
    }
  }

  Future<_HeldRepository> mountHeld(
    WidgetTester tester, {
    AppLanguage language = AppLanguage.english,
  }) async {
    late _HeldRepository repository;
    await _mountSettings(
      tester,
      KivoPalette.paan,
      Brightness.dark,
      const Size(800, 450),
      language: language,
      createRepository: (db) => repository = _HeldRepository(db),
      seed: (db) => db.upsertPlaylist(
        name: 'Fixture',
        url: 'https://tv.example/playlist',
        defaultEnabled: false,
      ),
    );
    return repository;
  }

  SemanticsNode row(WidgetTester tester, String title) =>
      // The details panel repeats the focused title; the list comes first.
      tester.getSemantics(find.text(title).first);

  Future<void> ok(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 200));
  }

  testWidgets('switch rows report their state to assistive technology', (
    tester,
  ) async {
    await mountHeld(tester);
    for (var i = 0; i < 6; i++) {
      await _down(tester);
    }
    expect(
      row(tester, 'Fixture'),
      isSemantics(
        isButton: true,
        hasToggledState: true,
        isToggled: false,
        hasTapAction: true,
      ),
    );
    // The state is announced once, not also as the word beside the switch.
    expect(row(tester, 'Fixture').label, isNot(contains('Off')));
  });

  testWidgets('a busy refresh keeps focus and cannot be activated again', (
    tester,
  ) async {
    final repository = await mountHeld(tester);
    for (var i = 0; i < 5; i++) {
      await _down(tester);
    }
    final focused = FocusManager.instance.primaryFocus;
    await ok(tester);
    expect(FocusManager.instance.primaryFocus, same(focused));
    expect(
      row(tester, 'Refresh channels'),
      isSemantics(
        isButton: true,
        hasEnabledState: true,
        isEnabled: false,
        hasTapAction: false,
        isLiveRegion: true,
      ),
    );
    await ok(tester);
    await ok(tester);
    expect(repository.refreshes, 1);

    repository.release.complete(true);
    await tester.runAsync(repository.playlists);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus, same(focused));
    expect(
      row(tester, 'Refresh channels'),
      isSemantics(isEnabled: true, hasTapAction: true),
    );
  });

  testWidgets('source failure messages fit a compact Bangla row', (
    tester,
  ) async {
    await tester.runAsync(loadKivoFont);
    final repository = await mountHeld(tester, language: AppLanguage.bangla);
    for (var i = 0; i < 6; i++) {
      await _down(tester);
    }
    for (final (message, release) in [
      (
        'উৎসটি বদলানো যায়নি। আবার চেষ্টা করতে OK চাপুন।',
        () => repository.release.completeError(StateError('fixture')),
      ),
      (
        'এর চ্যানেল রাখা যায়নি। চ্যানেল হালনাগাদ করুন।',
        () => repository.release.complete(false),
      ),
    ]) {
      repository.release = Completer<bool>();
      await ok(tester);
      release();
      await tester.pumpAndSettle();
      expect(
        tester
            .renderObject<RenderParagraph>(find.text(message))
            .didExceedMaxLines,
        isFalse,
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a source toggle submits once and can be retried on failure', (
    tester,
  ) async {
    final repository = await mountHeld(tester);
    for (var i = 0; i < 6; i++) {
      await _down(tester);
    }
    final focused = FocusManager.instance.primaryFocus;
    await ok(tester);
    await ok(tester);
    await ok(tester);
    expect(repository.toggles, [true]);
    expect(find.text('Updating channels…'), findsOneWidget);
    expect(
      row(tester, 'Refresh channels'),
      isSemantics(isEnabled: true),
    );

    repository.release.completeError(StateError('fixture'));
    await tester.pumpAndSettle();
    expect(
      find.text('Couldn’t change this source. Press OK to try again.'),
      findsOneWidget,
    );
    expect(row(tester, 'Fixture'), isSemantics(isToggled: false));
    expect(FocusManager.instance.primaryFocus, same(focused));

    repository.release = Completer<bool>();
    await ok(tester);
    expect(repository.toggles, [true, true]);
    repository.release.complete(false); // Switched on, channels not stored.
    await tester.pumpAndSettle();
    expect(
      find.text('Couldn’t save its channels. Use Refresh channels.'),
      findsOneWidget,
    );
  });

  for (final language in AppLanguage.values) {
    for (final scale in [1.0, ...largeTextScales]) {
      testWidgets(
        '${language.name} channel save failure reads in full at $scale',
        (tester) async {
          await tester.runAsync(loadKivoFont);
          useTextScale(tester, scale);
          final repository = await mountHeld(tester, language: language);
          // Stacked audio buttons add a step, so look for the row itself.
          bool onSource() => tester.any(
            find.descendant(
              of: find.byWidget(
                FocusManager.instance.primaryFocus!.context!.widget,
              ),
              matching: find.text('Fixture'),
            ),
          );
          for (var i = 0; i < 10 && !onSource(); i++) {
            await _down(tester);
          }
          await ok(tester);
          repository.release.complete(false);
          await tester.pumpAndSettle();

          final message = find.text(
            language == AppLanguage.english
                ? 'Couldn’t save its channels. Use Refresh channels.'
                : 'এর চ্যানেল রাখা যায়নি। চ্যানেল হালনাগাদ করুন।',
          );
          final text = tester.renderObject<RenderParagraph>(message);
          expect(text.didExceedMaxLines, isFalse);
          final state = find.text(language == AppLanguage.english ? 'Off' : 'বন্ধ');
          expect(
            tester.getTopLeft(state.last).dx - tester.getTopRight(message).dx,
            greaterThanOrEqualTo(AppSpacing.xs),
          );
        },
      );
    }

    testWidgets('${language.name} audio sync buttons stay on one line each', (
      tester,
    ) async {
      await tester.runAsync(loadKivoFont);
      await mountHeld(tester, language: language);
      for (var i = 0; i < 4; i++) {
        await _down(tester);
      }
      for (final label in language == AppLanguage.english
          ? ['Sound earlier', 'Sound later']
          : ['শব্দ আগে', 'শব্দ পরে']) {
        final text = tester.renderObject<RenderParagraph>(find.text(label));
        final lines = text.getBoxesForSelection(
          TextSelection(baseOffset: 0, extentOffset: label.length),
        );
        expect(lines.map((box) => box.top.round()).toSet(), hasLength(1));
      }
    });
  }

  testWidgets('refresh result follows language and source names stay literal', (
    tester,
  ) async {
    final repository = await _mountSettings(
      tester, KivoPalette.paan, Brightness.dark, const Size(1280, 720),
      seed: (db) async {
        await db.upsertPlaylist(
          name: 'Sort order',
          url: 'https://tv.example/playlist',
          defaultEnabled: false,
        );
      },
    );
    for (var i = 0; i < 5; i++) {
      await _down(tester);
    }
    expect(find.text('Fetch the latest channel lists from enabled sources.'), findsOneWidget);
    await _selectAndWaitForRefresh(tester, repository);
    expect(find.text('No sources turned on.'), findsOneWidget);
    await _down(tester);
    expect(find.text('Manage this channel source.'), findsOneWidget);
    expect(find.text('Alif TV'), findsNothing);

    for (var i = 0; i < 6; i++) {
      await _press(tester, LogicalKeyboardKey.arrowUp);
    }
    await _press(tester, LogicalKeyboardKey.select);
    expect(find.text('অ্যাপের ভাষা হিসেবে বাংলা বা ইংরেজি বেছে নিন।'), findsOneWidget);
    for (var i = 0; i < 5; i++) {
      await _down(tester);
    }
    expect(find.text('কোনো উৎস চালু নেই।'), findsOneWidget);
    expect(find.text('No sources turned on.'), findsNothing);
  });

  testWidgets('refresh reports a failed write, not stale available status', (
    tester,
  ) async {
    final repository = await _mountSettings(
      tester, KivoPalette.paan, Brightness.dark, const Size(960, 540),
      seed: (db) async {
        await db.upsertPlaylist(name: 'Fixture', url: 'https://tv.example/playlist');
        await (await db.database).execute('''
CREATE TRIGGER store_blocked BEFORE UPDATE OF available ON playlists
BEGIN SELECT RAISE(ABORT, 'fixture: disk write failed'); END
''');
      },
    );
    for (var i = 0; i < 5; i++) {
      await _down(tester);
    }
    await _selectAndWaitForRefresh(tester, repository);
    expect(find.text('Couldn’t refresh channels. Try again.').hitTestable(), findsOneWidget);
    expect(find.text('Channels refreshed.'), findsNothing);
    expect(find.text('Updating channels…'), findsNothing);
  });

  testWidgets('refresh keeps warm channel art without refetching it', (
    tester,
  ) async {
    _stubCacheDirectory(tester, cacheDirectory);
    final repository = await _mountSettings(
      tester, KivoPalette.paan, Brightness.dark, const Size(960, 540),
    );
    var requests = 0;
    late String url;
    await tester.runAsync(() async {
      // Let the cache manager reach the local server, not the test client.
      final testClient = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = testClient);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) {
        requests++;
        request.response
          ..headers.set('cache-control', 'max-age=3600')
          ..add([1, 2, 3])
          ..close();
      });
      url = 'http://127.0.0.1:${server.port}/logo.png';
      await DefaultCacheManager().getSingleFile(url);
    });
    for (var i = 0; i < 5; i++) {
      await _down(tester);
    }
    await _selectAndWaitForRefresh(tester, repository);
    await tester.runAsync(() => DefaultCacheManager().getSingleFile(url));
    expect(requests, 1);
  });

  testWidgets('compact Bangla details follow D-pad focus', (tester) async {
    await _mountSettings(tester, KivoPalette.paan, Brightness.dark,
        const Size(800, 450), language: AppLanguage.bangla);
    await _expectDetailsTraversal(tester, AppLanguage.bangla);
  });
}

void _stubCacheDirectory(WidgetTester tester, Directory directory) {
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(paths, (_) async => directory.path);
  addTearDown(() => messenger.setMockMethodCallHandler(paths, null));
}

Future<void> _selectAndWaitForRefresh(
  WidgetTester tester,
  PlaylistRepository repository,
) async {
  await tester.runAsync(() async {
    final refreshed = Completer<void>();
    void fetchChanged() {
      if (!repository.isFetching.value) refreshed.complete();
    }
    repository.isFetching.addListener(fetchChanged);
    try {
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await refreshed.future.timeout(const Duration(seconds: 3));
      // Drain the local playlist reads before the next frame.
      await repository.playlists();
      await repository.playlists();
    } finally {
      repository.isFetching.removeListener(fetchChanged);
    }
  });
  await tester.pumpAndSettle();
}

Future<void> _expectDetailsTraversal(WidgetTester tester, AppLanguage language) async {
  final bn = language == AppLanguage.bangla;
  final heading = find.text(bn ? 'ভাষা' : 'Language');
  final firstOption = find.text(bn ? 'অ্যাপের ভাষা' : 'App language').first;
  final scrollView = find.byType(ListView);
  for (final finder in [heading, firstOption]) {
    expect(finder.hitTestable(), findsOneWidget);
    final rect = tester.getRect(finder);
    final viewport = tester.getRect(scrollView);
    expect(rect.top, greaterThanOrEqualTo(viewport.top));
    expect(rect.bottom, lessThanOrEqualTo(viewport.bottom));
  }
  expect(Focus.of(tester.element(firstOption)).hasPrimaryFocus, isTrue);
  expect(find.text(bn ? 'অ্যাপের ভাষা হিসেবে বাংলা বা ইংরেজি বেছে নিন।' :
    'Choose English or Bangla for the app.'), findsOneWidget);
  await _down(tester);
  expect(find.text(bn ? 'সব পর্দার জন্য একটি রঙের থিম বেছে নিন।' :
    'Choose a colour palette for every screen.'), findsOneWidget);
  if (bn) expect(find.text('Colour theme'), findsNothing);
  await _down(tester);
  await _down(tester);
  expect(find.text(bn ? 'চ্যানেলের বর্ণানুক্রম বা উৎসের ক্রম বেছে নিন।' :
    'Choose alphabetical or source order for channels.'), findsOneWidget);
  await _down(tester);
  expect(find.text(bn ? 'টিভির ছবির সঙ্গে শব্দ মেলাতে সময় ঠিক করুন।' :
    'Adjust sound timing to match your TV picture.'), findsOneWidget);
  if (bn) {
    expect(find.text('Audio sync'), findsNothing);
    expect(find.text('অডিও সিঙ্ক'), findsNWidgets(2));
  }
}

Future<void> _down(WidgetTester tester) => _press(tester, LogicalKeyboardKey.arrowDown);

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

Future<void> _downTo(
  WidgetTester tester,
  bool Function() reached,
  String target,
) async {
  const maxSteps = 8;
  for (var i = 0; i < maxSteps && !reached(); i++) {
    await _down(tester);
  }
  expect(reached(), isTrue, reason: 'D-pad Down did not reach $target in $maxSteps steps');
}

void _expectSwitchVisible(
  WidgetTester tester,
  String row,
  KivoColors colors, {
  required bool on,
}) {
  final rowFinder = find.ancestor(
    of: find.text(row),
    matching: find.byType(FocusableTap),
  );
  expect(
    find.descendant(of: rowFinder, matching: find.text(on ? 'On' : 'Off')),
    findsOneWidget,
  );
  final trackFinder = find.descendant(
    of: rowFinder,
    matching: find.byType(AnimatedContainer),
  );
  final track = tester.widget<AnimatedContainer>(trackFinder).decoration! as BoxDecoration;
  final knob = _decoration(
    find.descendant(of: trackFinder, matching: find.byType(Container)).last,
  );
  for (final ground in [colors.panel, colors.panelHi]) {
    final edge = (track.border as Border?)?.top.color ?? track.color!;
    final fill = track.color == null || track.color!.a == 0 ? ground : track.color!;
    expect(_contrast(edge, ground), greaterThanOrEqualTo(3));
    expect(_contrast(knob.color!, fill), greaterThanOrEqualTo(3));
  }
}

BoxDecoration _decoration(Finder finder) =>
    (finder.evaluate().first.widget as Container).decoration! as BoxDecoration;

Future<PlaylistRepository> _mountSettings(
  WidgetTester tester,
  KivoPalette palette,
  Brightness brightness,
  Size size, {
  AppLanguage language = AppLanguage.english,
  Future<void> Function(DatabaseService)? seed,
  PlaylistRepository Function(DatabaseService)? createRepository,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final db = DatabaseService.forTesting();
  final repository =
      createRepository?.call(db) ?? PlaylistRepository(database: db);
  final container = ProviderContainer(
    overrides: [repositoryProvider.overrideWithValue(repository)],
  );
  await tester.runAsync(() async {
    if (seed != null) await seed(db);
    final playlists = container.listen(playlistsProvider.future, (_, _) {});
    await playlists.read();
    await container.read(paletteProvider.notifier).set(palette);
    await container.read(languageProvider.notifier).set(language);
  });
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await tester.runAsync(() async => (await db.database).close());
  });
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: Consumer(
        builder: (context, ref, _) => LanguageScope(
          language: ref.watch(languageProvider),
          child: MaterialApp(
            theme: AppTheme.build(ref.watch(paletteProvider), brightness),
            home: const SettingsScreen(),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return repository;
}

/// Source writes stay pending until the test releases them.
class _HeldRepository extends PlaylistRepository {
  _HeldRepository(DatabaseService db) : super(database: db);

  final toggles = <bool>[];
  int refreshes = 0;
  var release = Completer<bool>();

  @override
  Future<bool> setPlaylistEnabled(int playlistId, {required bool enabled}) {
    toggles.add(enabled);
    return release.future;
  }

  @override
  Future<bool> refreshAll({bool force = true}) {
    refreshes++;
    return release.future;
  }
}

double _contrast(Color a, Color b) {
  final first = a.computeLuminance() + 0.05;
  final second = b.computeLuminance() + 0.05;
  return first > second ? first / second : second / first;
}
