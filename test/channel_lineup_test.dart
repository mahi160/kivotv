import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivo/core/db/database_service.dart';
import 'package:kivo/models/channel.dart';
import 'package:kivo/providers/channel_lineup_provider.dart';
import 'package:kivo/providers/repository_provider.dart';
import 'package:kivo/services/playlist_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _CountingRepository extends PlaylistRepository {
  _CountingRepository(DatabaseService db) : super(database: db);

  int fullReads = 0;

  @override
  Future<List<Channel>> channels({
    String query = '',
    String? group,
    int? limit = 100,
    int offset = 0,
    bool sortAlpha = true,
  }) {
    if (limit == null) fullReads++;
    return super.channels(
      query: query,
      group: group,
      limit: limit,
      offset: offset,
      sortAlpha: sortAlpha,
    );
  }
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('the lineup reloads only when failures change visibility', () async {
    SharedPreferences.setMockInitialValues({});
    final db = DatabaseService.forTesting();
    addTearDown(() async => (await db.database).close());
    final playlist = await db.upsertPlaylist(
      name: 'Test',
      url: 'https://tv.example/playlist',
    );
    const news = Channel(id: 'n', name: 'News', url: 'https://tv.example/n');
    const sports = Channel(id: 's', name: 'Sports', url: 'https://tv.example/s');
    await db.replaceChannels(playlistId: playlist, channels: [news, sports]);
    final repository = _CountingRepository(db);
    final container = ProviderContainer(
      overrides: [repositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);
    final catalog = container.listen(channelLineupProvider, (_, _) {});
    await container.read(channelLineupProvider.future);

    // Let the debounced catalog version publish and any reload finish.
    Future<List<String>> visibleAfter(Future<void> write) async {
      await write;
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await container.read(channelLineupProvider.future);
      return [for (final c in catalog.read().requireValue.all) c.url];
    }

    final both = [news.url, sports.url];
    await visibleAfter(repository.recordChannelFailure(news));
    await visibleAfter(repository.recordChannelSuccess(news));
    await visibleAfter(repository.recordChannelFailure(news));
    await visibleAfter(repository.recordChannelFailure(news));
    expect(repository.fullReads, 1);

    expect(
      await visibleAfter(repository.recordChannelFailure(news)),
      [sports.url],
    );
    expect(repository.fullReads, 2);
    await visibleAfter(repository.recordChannelFailure(news));
    expect(repository.fullReads, 2);

    expect(await visibleAfter(repository.recordChannelSuccess(news)), both);
    expect(repository.fullReads, 3);
  });

  test(
    'full and favourites zap orders resolve the current saved state',
    () async {
      SharedPreferences.setMockInitialValues({});
      final db = DatabaseService.forTesting();
      addTearDown(() async => (await db.database).close());
      final playlist = await db.upsertPlaylist(
        name: 'Test',
        url: 'https://tv.example/playlist',
      );
      const news = Channel(
        id: 'news',
        name: 'News',
        url: 'https://tv.example/news',
      );
      const sports = Channel(
        id: 'sports',
        name: 'Sports',
        url: 'https://tv.example/sports',
      );
      await db.replaceChannels(playlistId: playlist, channels: [news, sports]);
      final container = ProviderContainer(
        overrides: [
          repositoryProvider.overrideWithValue(
            PlaylistRepository(database: db),
          ),
        ],
      );
      addTearDown(container.dispose);
      final catalog = container.listen(channelLineupProvider, (_, _) {});
      final initial = await container.read(channelLineupProvider.future);
      expect(initial.inOrder(null).map((channel) => channel.url), [
        news.url,
        sports.url,
      ]);

      final actions = container.read(channelLineupProvider.notifier);
      await actions.toggleFavorite(initial.all.first);
      final savedOrder = [news.url];
      final saved = catalog.read().requireValue;
      expect(saved.inOrder(savedOrder).single.isFavorite, isTrue);
      expect(saved.inOrder(null).first.isFavorite, isTrue);

      await actions.toggleFavorite(initial.all.first);
      expect(
        catalog.read().requireValue.inOrder(savedOrder).single.isFavorite,
        isFalse,
      );
      expect((await db.channels()).first.isFavorite, isFalse);
    },
  );
}
