import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import 'package:kivo/features/home/home_screen.dart';
import 'package:kivo/features/search/search_screen.dart';
import 'package:kivo/features/settings/settings_screen.dart';
import 'package:kivo/models/channel.dart';
import 'package:kivo/providers/channel_lineup_provider.dart';
import 'package:kivo/providers/dashboard_provider.dart';
import 'package:kivo/providers/palette_provider.dart';
import 'package:kivo/providers/repository_provider.dart';
import 'package:kivo/services/playlist_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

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
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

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

    expect(find.text('All'), findsNWidgets(2));
    expect(find.text('Watch again'), findsNothing);
    await _ok(tester);
    expect(find.text('Playing ${_news.name}'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _ok(tester);
    expect(find.text('Playing ${_news.name}'), findsOneWidget);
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

  testWidgets('Home offers search when there are no channel groups', (
    tester,
  ) async {
    await _mountHome(tester, size: const Size(960, 540), empty: true);

    expect(find.text('No channels available'), findsOneWidget);
    await _ok(tester);
    expect(find.text('Find a channel'), findsOneWidget);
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
    expect(find.text('Colour theme'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Colour theme'), findsNothing);
    await _ok(tester);
    expect(find.text('Colour theme'), findsOneWidget);
  });

  testWidgets('OK on a colour theme selects it', (tester) async {
    await _mountHome(tester, size: const Size(960, 540));
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Jamun'));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SettingsScreen)),
      listen: false,
    );
    expect(container.read(paletteProvider), KivoPalette.jamun);
    expect(find.text('In use'), findsOneWidget);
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
      url: 'https://tv.example/playlist',
    );
    await db.replaceChannels(
      playlistId: playlist,
      channels: empty ? [] : lineup,
    );
    if (history) {
      await db.markWatched(lineup.last.url);
      await db.setFavorite(lineup.first.url, true);
    }
    final recent = container.listen(recentProvider.future, (_, _) {});
    final channels = container.listen(channelLineupProvider.future, (_, _) {});
    final playlists = container.listen(playlistsProvider.future, (_, _) {});
    await Future.wait([recent.read(), channels.read(), playlists.read()]);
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
      child: MaterialApp.router(theme: AppTheme.dark(), routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return db;
}
