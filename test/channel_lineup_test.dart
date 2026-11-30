import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivo/core/db/database_service.dart';
import 'package:kivo/models/channel.dart';
import 'package:kivo/providers/channel_lineup_provider.dart';
import 'package:kivo/providers/repository_provider.dart';
import 'package:kivo/services/playlist_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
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
