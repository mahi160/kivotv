import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kivo/core/db/database_service.dart';
import 'package:kivo/core/router/app_router.dart';
import 'package:kivo/core/theme/app_theme.dart';
import 'package:kivo/features/home/home_screen.dart';
import 'package:kivo/features/search/search_screen.dart';
import 'package:kivo/models/channel.dart';
import 'package:kivo/providers/channel_lineup_provider.dart';
import 'package:kivo/providers/dashboard_provider.dart';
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
    final guideY = tester.getTopLeft(find.text('Live channels')).dy;
    expect(tester.getTopLeft(find.text('Watch again')).dy, lessThan(guideY));
    expect(tester.getTopLeft(find.text('Favourites')).dy, lessThan(guideY));

    await _ok(tester);
    expect(find.text('Playing ${_sport.name}'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _ok(tester);
    expect(find.text('Playing ${_sport.name}'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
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
      expect(
        find.text('Choose Save while watching to add a favourite.'),
        findsOneWidget,
      );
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
    for (var i = 1; i < lineup.length; i++) {
      await _move(tester, LogicalKeyboardKey.arrowDown);
    }
    await _ok(tester);
    expect(find.text('Playing ${lineup.last.name}'), findsOneWidget);
  });

  testWidgets('no history starts on a live channel and OK plays it directly', (
    tester,
  ) async {
    await _mountHome(tester, size: const Size(960, 540));

    expect(find.text('All channels'), findsOneWidget);
    expect(find.text('Watch again'), findsNothing);
    expect(
      find.text('Choose Save while watching to add a favourite.'),
      findsOneWidget,
    );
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

    await _move(tester, LogicalKeyboardKey.arrowLeft);
    await _move(tester, LogicalKeyboardKey.arrowDown);
    await _ok(tester);
    expect(find.text(_sport.name), findsNothing);

    await _move(tester, LogicalKeyboardKey.arrowRight);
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
    expect(find.text('Type a channel name to search.'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isTrue);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Find a channel'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);

    await tester.enterText(find.byType(TextField), 'Weekend');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.runAsync(() async => db.channels(query: 'Weekend'));
    await tester.pumpAndSettle();
    expect(find.text(_sport.name), findsOneWidget);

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

  testWidgets('Back closes Settings and OK reopens it', (tester) async {
    await _mountHome(tester, size: const Size(960, 540));
    await _move(tester, LogicalKeyboardKey.arrowUp);
    await _move(tester, LogicalKeyboardKey.arrowRight);
    await _ok(tester);
    expect(find.text('Preferences'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Preferences'), findsNothing);
    await _ok(tester);
    expect(find.text('Preferences'), findsOneWidget);
  });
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
