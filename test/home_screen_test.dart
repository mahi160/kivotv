import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:kivo/core/language.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kivo/core/db/database_service.dart';
import 'package:kivo/core/router/app_router.dart';
import 'package:kivo/core/theme/app_colors.dart';
import 'package:kivo/core/theme/app_spacing.dart';
import 'package:kivo/core/theme/app_theme.dart';
import 'package:kivo/core/widgets/channel_card.dart';
import 'package:kivo/core/widgets/focus_ring.dart';
import 'package:kivo/core/widgets/tv_channel_row.dart';
import 'package:kivo/core/widgets/update_dialog.dart';
import 'package:kivo/features/home/home_screen.dart';
import 'package:kivo/features/search/search_screen.dart';
import 'package:kivo/features/settings/settings_screen.dart';
import 'package:kivo/models/channel.dart';
import 'package:kivo/providers/channel_lineup_provider.dart';
import 'package:kivo/providers/dashboard_provider.dart';
import 'package:kivo/providers/palette_provider.dart';
import 'package:kivo/providers/repository_provider.dart';
import 'package:kivo/services/app_updater.dart';
import 'package:kivo/services/playlist_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/large_text.dart';

const _news = Channel(
  id: 'news',
  name: 'Evening News',
  url: 'https://tv.example/news',
  group: 'News',
);
const _sport = Channel(
  id: 'sport',
  name: 'Weekend Sports',
  url: 'https://tv.example/sport',
  group: 'Sports',
);

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await loadKivoFont();
  });

  for (final scale in largeTextScales) {
    for (final language in AppLanguage.values) {
      testWidgets('the guide fits ${language.name} text at $scale', (
        tester,
      ) async {
        useTextScale(tester, scale);
        final lineup = [
          const Channel(
            id: '1',
            name: 'Independent Television Network Bangladesh International',
            url: 'https://tv.example/long',
            group: 'Entertainment',
          ),
          const Channel(
            id: '2',
            name: 'বাংলাদেশ টেলিভিশন চট্টগ্রাম আন্তর্জাতিক সম্প্রচার',
            url: 'https://tv.example/bangla',
            group: 'News',
          ),
        ];
        await _mountHome(
          tester,
          size: const Size(800, 450),
          lineup: lineup,
          history: true,
          language: language,
        );
        expect(tester.takeException(), isNull);
        expect(clippedText(tester), isEmpty);
        // Watch again → header → back down, then into the grid.
        for (final key in [
          LogicalKeyboardKey.arrowUp,
          LogicalKeyboardKey.arrowDown,
          LogicalKeyboardKey.arrowDown,
        ]) {
          await _move(tester, key);
        }
        expect(tester.takeException(), isNull);
        await _ok(tester);
        expect(find.textContaining('Playing'), findsOneWidget);
      });
    }
  }
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('channels that load under a dialog leave the remote on it', (
    tester,
  ) async {
    final db = await _mountHome(
      tester,
      size: const Size(1280, 720),
      empty: true,
    );
    final home = tester.element(find.byType(HomeScreen));
    final container = ProviderScope.containerOf(home, listen: false);
    unawaited(
      showUpdateDialog(
        home,
        const AppRelease(version: '9.0.0', apkUrl: 'https://tv.example/apk'),
      ),
    );
    await tester.pumpAndSettle();

    await tester.runAsync(() async {
      final playlist = await db.upsertPlaylist(
        name: 'Example TV',
        url: 'https://tv.example/playlist',
      );
      await db.replaceChannels(playlistId: playlist, channels: [_news]);
      final channels = container.listen(channelLineupProvider.future, (_, _) {});
      container.invalidate(channelLineupProvider);
      await channels.read();
    });
    await tester.pumpAndSettle();
    expect(find.text(_news.name), findsOneWidget);

    // The remote is still on the dialog: Later closes it, playing nothing.
    await _move(tester, LogicalKeyboardKey.arrowLeft);
    await _ok(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.textContaining('Playing'), findsNothing);

    // Closing it hands the remote to the guide that arrived meanwhile.
    await _ok(tester);
    expect(find.text('Playing ${_news.name}'), findsOneWidget);
  });

  testWidgets('one OK resumes the latest channel and Back restores the guide', (
    tester,
  ) async {
    final requests = <PlaybackRequest>[];
    await _mountHome(
      tester,
      size: const Size(1280, 720),
      history: true,
      onPlayback: requests.add,
    );
    final gridY = tester.getTopLeft(find.text(_news.name)).dy;
    expect(tester.getTopLeft(find.text('Watch again')).dy, lessThan(gridY));
    expect(find.text('Favourites'), findsOneWidget);

    await _ok(tester);
    expect(find.text('Playing ${_sport.name}'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _ok(tester);
    expect(find.text('Playing ${_sport.name}'), findsOneWidget);

    // Resume → rail (All) → Favourites → its first channel.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _move(tester, LogicalKeyboardKey.arrowLeft);
    await _move(tester, LogicalKeyboardKey.arrowUp);
    await _move(tester, LogicalKeyboardKey.arrowRight);
    await _ok(tester);
    expect(find.text('Playing ${_news.name}'), findsOneWidget);
    expect(requests.map((request) => request.favouriteUrls), [
      null,
      null,
      [_news.url],
    ]);
  });

  testWidgets(
    'Back finds a live channel when the opening favourite is removed',
    (tester) async {
      await _mountHome(tester, size: const Size(960, 540), history: true);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(HomeScreen)),
        listen: false,
      );
      await _move(tester, LogicalKeyboardKey.arrowLeft);
      await _move(tester, LogicalKeyboardKey.arrowUp);
      await _move(tester, LogicalKeyboardKey.arrowRight);
      await _ok(tester);
      expect(find.text('Playing ${_news.name}'), findsOneWidget);

      await tester.runAsync(
        () => container
            .read(channelLineupProvider.notifier)
            .toggleFavorite(_news),
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Favourites'), findsNothing);
      await _ok(tester);
      expect(find.text('Playing ${_news.name}'), findsOneWidget);
    },
  );

  testWidgets('the D-pad reaches channels past the old shelf limit', (
    tester,
  ) async {
    final lineup = [
      for (var i = 0; i <= 35; i++)
        Channel(
          id: 'news-$i',
          name: 'Channel ${i.toString().padLeft(3, '0')}',
          url: 'https://tv.example/news/$i',
          group: 'News',
        ),
    ];
    await _mountHome(tester, size: const Size(800, 450), lineup: lineup);
    // Five per row: the last channel starts the eighth row.
    for (var row = 1; row < 8; row++) {
      await _move(tester, LogicalKeyboardKey.arrowDown);
    }
    await _ok(tester);
    expect(find.text('Playing ${lineup.last.name}'), findsOneWidget);
  });

  testWidgets('no history starts on a live channel and OK plays it directly', (
    tester,
  ) async {
    await _mountHome(tester, size: const Size(960, 540));

    final all = find.text('All').hitTestable();
    expect(all, findsOneWidget);
    expect(tester.getSemantics(all), isSemantics(isButton: true, isSelected: true));
    expect(find.text('Watch again'), findsNothing);
    await _ok(tester);
    expect(find.text('Playing ${_news.name}'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _ok(tester);
    expect(find.text('Playing ${_news.name}'), findsOneWidget);
  });

  testWidgets('compact guide tiles keep similar names readable', (
    tester,
  ) async {
    final names = [
      'Evening News',
      'Weekend Sports',
      'Star Sports Select 1',
      'Star Sports Select 2',
      'সময় টেলিভিশন চট্টগ্রাম',
    ];
    final lineup = [
      for (final (i, name) in names.indexed)
        Channel(id: '$i', name: name, url: 'https://tv.example/$i'),
    ];
    final db = await _mountHome(
      tester,
      size: const Size(800, 450),
      lineup: lineup,
    );
    await tester.runAsync(
      () => db.setFavorite('https://tv.example/1', true),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(HomeScreen)),
      listen: false,
    );
    container.invalidate(channelLineupProvider);
    await _drain(tester, db);

    for (final name in names) {
      final tile = find.descendant(
        of: find.byType(ChannelCard),
        matching: find.text(name),
      );
      expect(
        tester.renderObject<RenderParagraph>(tile).didExceedMaxLines,
        isFalse,
        reason: name,
      );
    }
    final starred = tester.getSemantics(
      find.descendant(
        of: find.byType(ChannelCard),
        matching: find.text('Weekend Sports'),
      ).first,
    );
    for (final part in [
      RegExp(r'Channel \d'),
      RegExp('Weekend Sports'),
      RegExp('Favourite'),
    ]) {
      expect(starred.label, contains(part));
    }
    // The number is announced once, as "Channel n".
    expect(RegExp(r'\d').allMatches(starred.label), hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a guide group filters browsing, not playback order', (
    tester,
  ) async {
    final requests = <PlaybackRequest>[];
    await _mountHome(
      tester,
      size: const Size(960, 540),
      onPlayback: requests.add,
    );

    // First channel → rail (All) → News; OK on a group moves into its grid.
    await _move(tester, LogicalKeyboardKey.arrowLeft);
    await _move(tester, LogicalKeyboardKey.arrowDown);
    expect(find.text(_sport.name), findsNothing);
    await _ok(tester);
    await _ok(tester);
    expect(find.text('Playing ${_news.name}'), findsOneWidget);
    expect(requests.single.favouriteUrls, isNull);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _ok(tester);
    expect(find.text('Playing ${_news.name}'), findsOneWidget);
  });

  testWidgets('reduced motion scrolls to the focused tile at once', (
    tester,
  ) async {
    final lineup = [
      for (var i = 0; i < 30; i++)
        Channel(id: '$i', name: 'Channel $i', url: 'https://tv.example/$i'),
    ];
    await _mountHome(tester, size: const Size(960, 540), lineup: lineup);
    ScrollPosition grid() => tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byType(GridView),
            matching: find.byType(Scrollable),
          ),
        )
        .position;
    Future<double> settledOffsetAfterDown({required bool still}) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(disableAnimations: still);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      // Focus, then the scroll that follows it.
      await tester.pump();
      await tester.pump();
      final immediate = grid().pixels;
      await tester.pumpAndSettle();
      return still ? immediate - grid().pixels : grid().pixels - immediate;
    }

    addTearDown(
      tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
    );
    await settledOffsetAfterDown(still: false); // Onto a lower row.
    expect(await settledOffsetAfterDown(still: false), greaterThan(0));
    final before = grid().pixels;
    expect(await settledOffsetAfterDown(still: true), 0);
    expect(grid().pixels, greaterThan(before));
  });

  testWidgets('clicking a group selects it and moves to its first channel', (
    tester,
  ) async {
    await _mountHome(tester, size: const Size(960, 540));
    Future<void> click(String group) async {
      await tester.tap(find.text(group));
      await tester.pumpAndSettle();
    }

    Future<void> play(Channel channel) async {
      await _ok(tester);
      expect(find.text('Playing ${channel.name}'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }

    // Before any playback: a Back right after the player is an echo guard.
    await click('Sports');
    await tester.binding.handlePopRoute(); // Back returns to All.
    await tester.pumpAndSettle();
    await play(_news);

    await click('Sports'); // All is active and News is first.
    await play(_sport);
    await click('Sports'); // Already selected.
    await play(_sport);

    // Rail → News → its first channel, by remote.
    await _move(tester, LogicalKeyboardKey.arrowLeft);
    await _move(tester, LogicalKeyboardKey.arrowUp);
    await _move(tester, LogicalKeyboardKey.arrowRight);
    await play(_news);
  });

  testWidgets('clicking a group from a scrolled grid starts at its top', (
    tester,
  ) async {
    final lineup = [
      for (var i = 0; i < 36; i++)
        Channel(
          id: '$i',
          name: 'Channel ${'$i'.padLeft(2, '0')}',
          url: 'https://tv.example/$i',
          group: i < 30 ? 'News' : 'Sports',
        ),
    ];
    await _mountHome(tester, size: const Size(960, 540), lineup: lineup);
    for (var row = 0; row < 5; row++) {
      await _move(tester, LogicalKeyboardKey.arrowDown);
    }
    await tester.tap(find.text('Sports'));
    await tester.pumpAndSettle();
    await _ok(tester);
    expect(find.text('Playing Channel 30'), findsOneWidget);
  });

  testWidgets('empty Home offers Retry and keeps Search in the header', (
    tester,
  ) async {
    await _mountHome(tester, size: const Size(960, 540), empty: true);

    expect(find.text('No channels available'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    await _move(tester, LogicalKeyboardKey.arrowUp);
    await _ok(tester);
    expect(find.text('Find a channel'), findsOneWidget);
  });

  testWidgets('the first fetch shows loading, never No channels', (
    tester,
  ) async {
    final source = await _FixtureSource.start(tester);
    late PlaylistRepository repository;
    late Future<bool> fetch;
    final db = await _mountHome(
      tester,
      size: const Size(960, 540),
      empty: true,
      sourceUrl: source.url,
      beforePump: (value) async {
        repository = value;
        fetch = value.refreshAll();
        await source.requested(1);
      },
    );
    expect(find.text('Loading channels…'), findsOneWidget);
    expect(find.text('No channels available'), findsNothing);

    source.release();
    await tester.runAsync(() => fetch);
    expect(repository.isFetching.value, isFalse);
    await tester.pump();
    expect(find.text('No channels available'), findsNothing);
    await _drain(tester, db);
    await _ok(tester);
    expect(find.text('Playing Fixture One'), findsOneWidget);
  });

  testWidgets('Retry fetches once under repeated OK and reaches the guide', (
    tester,
  ) async {
    final source = await _FixtureSource.start(tester);
    late PlaylistRepository repository;
    final db = await _mountHome(
      tester,
      size: const Size(960, 540),
      empty: true,
      sourceUrl: source.url,
      beforePump: (value) async {
        repository = value;
        source.release(status: HttpStatus.internalServerError);
        await value.refreshAll();
      },
    );
    await _drain(tester, db);
    expect(find.text('Couldn’t reach your sources'), findsOneWidget);

    source.hold();
    final retry = FocusManager.instance.primaryFocus;
    await tester.runAsync(() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await source.requested(2);
    });
    await tester.pump();
    for (var i = 0; i < 2; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
    }
    expect(find.text('Retrying…'), findsOneWidget);
    expect(FocusManager.instance.primaryFocus, same(retry));

    source.release();
    await _fetchSettles(tester, repository);
    await _drain(tester, db);
    expect(source.requests, 2);
    await _ok(tester);
    expect(find.text('Playing Fixture One'), findsOneWidget);
  });

  testWidgets('Manage sources, enable one, then Back reaches the guide', (
    tester,
  ) async {
    final source = await _FixtureSource.start(tester);
    source.release();
    late PlaylistRepository repository;
    final db = await _mountHome(
      tester,
      size: const Size(960, 540),
      empty: true,
      sourceUrl: source.url,
      sourceEnabled: false,
      beforePump: (value) async => repository = value,
    );
    expect(find.text('All sources are off'), findsOneWidget);
    await _ok(tester);
    expect(find.byType(SettingsScreen), findsOneWidget);

    final row = find.text('Example TV');
    await tester.scrollUntilVisible(row, 200, scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(row);
      await source.requested(1);
    });
    await _fetchSettles(tester, repository);
    await _drain(tester, db);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _ok(tester);
    expect(find.text('Playing Fixture One'), findsOneWidget);
  });

  testWidgets('a failed local read offers Retry, then shows the guide', (
    tester,
  ) async {
    final db = await _mountHome(
      tester,
      size: const Size(960, 540),
      beforePump: (_) async {},
      breakReads: true,
    );
    await _drain(tester, db);
    expect(find.text('Couldn’t load channels'), findsOneWidget);
    await tester.runAsync(() async {
      await (await db.database).execute(
        'ALTER TABLE unavailable_channels RENAME TO channels',
      );
    });
    await _ok(tester);
    await _drain(tester, db);
    await _ok(tester);
    expect(find.text('Playing ${_news.name}'), findsOneWidget);
  });

  testWidgets('cached channels stay on screen during a refresh', (tester) async {
    await _mountHome(
      tester,
      size: const Size(960, 540),
      beforePump: (repository) async => repository.isFetching.value = true,
    );
    expect(find.text(_news.name), findsOneWidget);
    expect(find.text('Loading channels…'), findsNothing);
  });

  testWidgets('Back dismisses search input and restores the played result', (
    tester,
  ) async {
    final db = await _mountHome(
      tester,
      size: const Size(960, 540),
      history: true,
    );
    await _move(tester, LogicalKeyboardKey.arrowUp);
    await _ok(tester);
    expect(find.text(_sport.name), findsOneWidget);
    expect(find.text(_news.name), findsOneWidget);
    expect(tester.testTextInput.isVisible, isTrue);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Find a channel'), findsOneWidget);
    expect(find.text(_sport.name), findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);

    await tester.enterText(find.byType(TextField), 'Weekend');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.runAsync(() async => db.channels(query: 'Weekend'));
    await tester.pumpAndSettle();
    expect(find.text(_sport.name), findsOneWidget);
    expect(find.text(_news.name), findsNothing);
    // The result carries its lineup number, as on its Home tile.
    expect(
      find.descendant(of: find.byType(TvChannelRow), matching: find.text('2')),
      findsOneWidget,
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await _ok(tester);
    expect(find.text('Playing ${_sport.name}'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Weekend'), findsOneWidget);
    await _ok(tester);
    expect(find.text('Playing ${_sport.name}'), findsOneWidget);
  });

  testWidgets('search retry retains focus and hands it to the result', (
    tester,
  ) async {
    final db = await _mountHome(tester, size: const Size(960, 540));
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();

    await tester.runAsync(() async {
      await db.channels(query: 'Weekend');
      final connection = await db.database;
      await connection.execute(
        'ALTER TABLE channels RENAME TO unavailable_channels',
      );
    });
    await tester.enterText(find.byType(TextField), 'Weekend');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.runAsync(() async {
      final connection = await db.database;
      await connection.execute(
        'ALTER TABLE unavailable_channels RENAME TO channels',
      );
      await db.channels(query: 'Weekend');
    });
    await tester.pumpAndSettle();
    expect(find.text('Retry search'), findsOneWidget);

    await _move(tester, LogicalKeyboardKey.arrowDown);
    final retry = FocusManager.instance.primaryFocus;
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(find.text('Retrying…'), findsOneWidget);
    expect(FocusManager.instance.primaryFocus, same(retry));
    await tester.runAsync(() async => db.channels(query: 'Weekend'));
    await tester.pumpAndSettle();
    await _ok(tester);
    expect(find.text('Playing ${_sport.name}'), findsOneWidget);
  });

  testWidgets('buttons are pills; tiles, rows and the resume card are flat', (
    tester,
  ) async {
    await _mountHome(tester, size: const Size(960, 540), history: true);
    for (final button in ['Search', 'Settings']) {
      _expectShape(tester, find.text(button), AppSpacing.pill);
    }
    final resume = find.text('Watch again');
    _expectShape(tester, resume, AppSpacing.radius);
    expect(_box(tester, resume).gradient, isNull);
    _expectShape(tester, find.text('Sports'), AppSpacing.radius);
    _expectTiles(tester);

    for (final screen in ['Settings', 'Search']) {
      await tester.tap(find.text(screen));
      await tester.pumpAndSettle();
      _expectShape(tester, find.text('Back'), AppSpacing.pill);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('Back closes Settings and OK reopens it', (tester) async {
    await _mountHome(tester, size: const Size(960, 540));
    await _move(tester, LogicalKeyboardKey.arrowUp);
    await _move(tester, LogicalKeyboardKey.arrowRight);
    await _ok(tester);
    final settings = find.byType(SettingsScreen);
    final language = find.descendant(
      of: settings,
      matching: find.text('Language'),
    ).hitTestable();
    expect(language, findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(settings, findsNothing);
    await _ok(tester);
    expect(language, findsOneWidget);
  });

  testWidgets('OK on a colour theme selects it', (tester) async {
    await _mountHome(tester, size: const Size(960, 540));
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await _move(tester, LogicalKeyboardKey.arrowDown);
    await _ok(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SettingsScreen)),
      listen: false,
    );
    expect(container.read(paletteProvider), KivoPalette.jamun);
    expect(find.text('Jamun').hitTestable(), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Jamun colour theme')),
      isSemantics(isButton: true, isSelected: true),
    );
  });
}

/// The focusable around [label] is drawn and ringed with [radius].
void _expectShape(WidgetTester tester, Finder label, double radius) {
  final ring = find.ancestor(of: label, matching: find.byType(FocusRing));
  expect(tester.widget<FocusRing>(ring.first).radius, radius);
  expect(_box(tester, label).borderRadius, BorderRadius.circular(radius));
}

/// Every grid tile rings its logo and clips it at the one small radius.
void _expectTiles(WidgetTester tester) {
  final cards = find.byType(ChannelCard);
  expect(cards, findsWidgets);
  final rings = find.descendant(of: cards, matching: find.byType(FocusRing));
  expect(rings, findsNWidgets(cards.evaluate().length));
  for (final ring in tester.widgetList<FocusRing>(rings)) {
    expect(ring.radius, AppSpacing.radius);
  }
  for (final logo in tester.widgetList<ClipRRect>(
    find.descendant(of: cards, matching: find.byType(ClipRRect)),
  )) {
    expect(logo.borderRadius, BorderRadius.circular(AppSpacing.radius));
  }
}

/// The surface directly inside the focus ring around [label].
BoxDecoration _box(WidgetTester tester, Finder label) {
  final ring = find.ancestor(of: label, matching: find.byType(FocusRing));
  final surface = find.descendant(
    of: ring.first,
    matching: find.byType(Container),
  );
  return tester.widget<Container>(surface.first).decoration! as BoxDecoration;
}

/// A local M3U source whose response the test releases.
class _FixtureSource {
  _FixtureSource._(this.url);

  final String url;
  int requests = 0;
  // Root-zone async objects, so the real server sees them complete.
  var _response = Zone.root.run(Completer<int>.new);
  final _arrivals = Zone.root.run(StreamController<void>.broadcast);

  void hold() => _response = Zone.root.run(Completer<int>.new);

  void release({int status = HttpStatus.ok}) => _response.complete(status);

  Future<void> requested(int count) async {
    while (requests < count) {
      await _arrivals.stream.first.timeout(const Duration(seconds: 3));
    }
  }

  static Future<_FixtureSource> start(WidgetTester tester) async {
    // Fetches must reach the local server, not the widget-test client.
    final testClient = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = testClient);
    final server = (await tester.runAsync(
      () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    ))!;
    addTearDown(() => server.close(force: true));
    final source = _FixtureSource._('http://127.0.0.1:${server.port}/list.m3u');
    await tester.runAsync(() async {
      server.listen((request) async {
        source.requests++;
        source._arrivals.add(null);
        request.response.statusCode = await source._response.future;
        request.response.write(
          '#EXTM3U\n#EXTINF:-1,Fixture One\nhttps://tv.example/one\n',
        );
        await request.response.close();
      });
    });
    return source;
  }
}

Future<void> _fetchSettles(
  WidgetTester tester,
  PlaylistRepository repository,
) => tester.runAsync(() async {
  final idle = Completer<void>();
  void changed() {
    if (!repository.isFetching.value && !idle.isCompleted) idle.complete();
  }

  repository.isFetching.addListener(changed);
  changed();
  try {
    await idle.future.timeout(const Duration(seconds: 3));
  } finally {
    repository.isFetching.removeListener(changed);
  }
});

/// Lets provider reloads finish their database reads, then renders them.
Future<void> _drain(WidgetTester tester, DatabaseService db) async {
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(db.playlists);
    await tester.pump(const Duration(milliseconds: 200));
  }
  await tester.pumpAndSettle();
}

Future<void> _ok(WidgetTester tester) =>
    _move(tester, LogicalKeyboardKey.select);

Future<void> _move(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

Future<DatabaseService> _mountHome(
  WidgetTester tester, {
  required Size size,
  bool history = false,
  bool empty = false,
  AppLanguage language = AppLanguage.english,
  String sourceUrl = 'https://tv.example/playlist',
  bool sourceEnabled = true,
  bool breakReads = false,
  Future<void> Function(PlaylistRepository)? beforePump,
  List<Channel> lineup = const [_news, _sport],
  ValueChanged<PlaybackRequest>? onPlayback,
}) async {
  await tester.binding.setSurfaceSize(size);
  final db = DatabaseService.forTesting();
  final repository = PlaylistRepository(database: db);
  final container = ProviderContainer(
    overrides: [repositoryProvider.overrideWithValue(repository)],
  );
  final router = GoRouter(
    routes: [
      GoRoute(path: AppRoutes.home, builder: (_, _) => const HomeScreen()),
      GoRoute(path: AppRoutes.search, builder: (_, _) => const SearchScreen()),
      GoRoute(
        path: AppRoutes.settings,
        builder: (_, _) => const SettingsScreen(),
      ),
      GoRoute(
        path: AppRoutes.player,
        builder: (_, state) {
          final request = state.extra as PlaybackRequest;
          onPlayback?.call(request);
          return Scaffold(body: Text('Playing ${request.channel.name}'));
        },
      ),
    ],
  );

  await tester.runAsync(() async {
    final playlist = await db.upsertPlaylist(
      name: 'Example TV',
      url: sourceUrl,
      defaultEnabled: sourceEnabled,
    );
    await db.replaceChannels(
      playlistId: playlist,
      channels: empty ? [] : lineup,
    );
    if (history) {
      await db.markWatched(lineup.last.url);
      await db.setFavorite(lineup.first.url, true);
    }
    if (breakReads) {
      await (await db.database).execute(
        'ALTER TABLE channels RENAME TO unavailable_channels',
      );
      return;
    }
    final recent = container.listen(recentProvider.future, (_, _) {});
    final channels = container.listen(channelLineupProvider.future, (_, _) {});
    final playlists = container.listen(playlistsProvider.future, (_, _) {});
    await Future.wait([recent.read(), channels.read(), playlists.read()]);
    await beforePump?.call(repository);
  });

  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    router.dispose();
    container.dispose();
    await tester.runAsync(() async => (await db.database).close());
  });

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: LanguageScope(
        language: language,
        child: MaterialApp.router(
          theme: AppTheme.dark(),
          routerConfig: router,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return db;
}
