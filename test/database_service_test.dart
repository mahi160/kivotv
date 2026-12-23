import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kivo/core/db/database_service.dart';
import 'package:kivo/models/channel.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<void> _createV9Fixture(String path) async {
  final legacy = await openDatabase(
    path,
    version: 9,
    onConfigure: (db) => db.execute('PRAGMA foreign_keys=ON'),
    onCreate: (db, _) async {
      final batch = db.batch();
      batch.execute('''
CREATE TABLE playlists (
  id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL,
  url TEXT NOT NULL UNIQUE, last_refreshed_at INTEGER,
  enabled INTEGER NOT NULL DEFAULT 1
)''');
      batch.execute('''
CREATE TABLE channels (
  id TEXT NOT NULL, playlist_id INTEGER NOT NULL, name TEXT NOT NULL,
  url TEXT NOT NULL UNIQUE, logo TEXT, group_name TEXT,
  search_text TEXT NOT NULL, is_favorite INTEGER NOT NULL DEFAULT 0,
  FOREIGN KEY (playlist_id) REFERENCES playlists (id) ON DELETE CASCADE
)''');
      batch.execute('''
CREATE TABLE channel_playlists (
  channel_url TEXT NOT NULL, playlist_id INTEGER NOT NULL,
  PRIMARY KEY (channel_url, playlist_id),
  FOREIGN KEY (channel_url) REFERENCES channels (url) ON DELETE CASCADE,
  FOREIGN KEY (playlist_id) REFERENCES playlists (id) ON DELETE CASCADE
)''');
      batch.execute('''
CREATE TABLE recently_watched (
  channel_url TEXT PRIMARY KEY, watched_at INTEGER NOT NULL,
  FOREIGN KEY (channel_url) REFERENCES channels (url) ON DELETE CASCADE
)''');
      batch.execute('''
INSERT INTO playlists (id, name, url) VALUES
  (1, 'A', 'kivo://tflix'), (2, 'Retiring too', 'kivo://footmad/old'),
  (3, 'B', 'kivo://b'), (4, 'C', 'kivo://c')''');
      batch.execute('''
INSERT INTO channels (id, playlist_id, name, url, search_text, is_favorite) VALUES
  ('x', 1, 'Shared', 'shared', 'shared', 1),
  ('y', 2, 'Retired', 'retired', 'retired', 0),
  ('z', 4, 'Zed', 'unrelated', 'zed', 0)''');
      batch.execute('''
INSERT INTO channel_playlists (channel_url, playlist_id) VALUES
  ('shared', 1), ('shared', 2), ('shared', 3), ('shared', 4),
  ('retired', 1), ('retired', 2), ('unrelated', 4)''');
      batch.execute("INSERT INTO recently_watched VALUES ('shared', 123456)");
      await batch.commit(noResult: true);
    },
  );
  await legacy.close();
}

Channel _ch(String url, {String name = 'Ch', String? group}) =>
    Channel(id: url, name: name, url: url, group: group);

void main() {
  // sqflite delegates to a platform channel by default; ffi replaces that
  // with a pure-Dart/native sqlite3 binding so DatabaseService (unmodified)
  // runs against a real database in plain `flutter test`.
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  // A fresh, uniquely-named file per test — DatabaseService.forTesting
  // bypasses the app-wide singleton, but sqflite_common_ffi's own factory
  // caches connections by path, so reusing the literal ':memory:' string
  // across tests silently returns the *same* database instead of an empty
  // one. A unique temp file per test sidesteps that cache entirely.
  var dbCounter = 0;
  late DatabaseService db;
  late File dbFile;
  setUp(() {
    dbFile = File(
      p.join(Directory.systemTemp.path, 'kivo_test_${dbCounter++}.db'),
    );
    db = DatabaseService.forTesting(dbPath: dbFile.path);
  });
  tearDown(() async {
    if (await dbFile.exists()) await dbFile.delete();
  });

  test('v9 upgrade preserves channels also listed by surviving sources', () async {
    await _createV9Fixture(dbFile.path);
    for (var open = 0; open < 3; open++) {
      final service = DatabaseService.forTesting(dbPath: dbFile.path);
      final upgraded = await service.database;
      try {
        expect(await upgraded.getVersion(), 11);
        expect((await service.playlists()).map((p) => p.id), [3, 4]);
        final channels = await service.channels();
        expect(channels.map((c) => c.url), ['shared', 'unrelated']);
        final [shared, unrelated] = channels;
        expect(shared.playlistId, 3);
        expect(shared.isFavorite, isTrue);
        expect(shared.name, 'Shared');
        expect(unrelated.playlistId, 4);
        expect(unrelated.name, 'Zed');
        expect(unrelated.isFavorite, isFalse);
        expect(await upgraded.query('recently_watched'), [
          {'channel_url': 'shared', 'watched_at': 123456},
        ]);
        expect(await upgraded.query('channel_playlists', orderBy: 'channel_url, playlist_id'), [
          {'channel_url': 'shared', 'playlist_id': 3},
          {'channel_url': 'shared', 'playlist_id': 4},
          {'channel_url': 'unrelated', 'playlist_id': 4},
        ]);
        expect(await upgraded.query('channels'), hasLength(2));
        expect(await upgraded.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      } finally {
        await upgraded.close();
      }
    }
  });

  group('replaceChannels — last_refreshed_at (AUDIT.md P0-2)', () {
    test('upsertPlaylist alone does not stamp last_refreshed_at', () async {
      final id = await db.upsertPlaylist(
        name: 'A',
        url: 'https://a.example/pl.m3u',
      );
      final playlist = (await db.playlists()).single;
      expect(playlist.id, id);
      expect(playlist.lastRefreshedAt, isNull);
    });

    test(
      'replaceChannels stamps last_refreshed_at even with zero channels',
      () async {
        final id = await db.upsertPlaylist(
          name: 'A',
          url: 'https://a.example/pl.m3u',
        );
        await db.replaceChannels(
          playlistId: id,
          channels: [_ch('https://a.example/1')],
        );

        final playlist = (await db.playlists()).single;
        expect(playlist.lastRefreshedAt, isNotNull);
      },
    );
  });

  group('replaceChannels — cross-playlist ownership (AUDIT.md P0-3)', () {
    test(
      'a URL owned by another playlist keeps its original metadata and owner',
      () async {
        final a = await db.upsertPlaylist(name: 'A', url: 'kivo://a');
        final b = await db.upsertPlaylist(name: 'B', url: 'kivo://b');
        const sharedUrl = 'https://cdn.example/shared.m3u8';

        await db.replaceChannels(
          playlistId: a,
          channels: [_ch(sharedUrl, name: 'From A', group: 'Sports')],
        );
        // B's refresh also lists the same URL, with different metadata.
        await db.replaceChannels(
          playlistId: b,
          channels: [_ch(sharedUrl, name: 'From B', group: 'Akash Sports')],
        );

        final found = await db.channels(query: '');
        expect(found, hasLength(1)); // one metadata row, not two
        expect(
          found.single.name,
          'From A',
        ); // first owner wins, never reparented
        expect(found.single.playlistId, a);
      },
    );

    test('disabling the metadata owner does not hide a URL another enabled '
        'playlist also lists', () async {
      final a = await db.upsertPlaylist(name: 'A', url: 'kivo://a');
      final b = await db.upsertPlaylist(name: 'B', url: 'kivo://b');
      const sharedUrl = 'https://cdn.example/shared.m3u8';

      await db.replaceChannels(playlistId: a, channels: [_ch(sharedUrl)]);
      await db.replaceChannels(playlistId: b, channels: [_ch(sharedUrl)]);

      await db.setPlaylistEnabled(a, enabled: false);

      final found = await db.channels(query: '');
      expect(
        found,
        hasLength(1),
        reason: 'B still lists the URL and is enabled, so it must stay visible',
      );
    });

    test('disabling every playlist that lists a URL hides it', () async {
      final a = await db.upsertPlaylist(name: 'A', url: 'kivo://a');
      final b = await db.upsertPlaylist(name: 'B', url: 'kivo://b');
      const sharedUrl = 'https://cdn.example/shared.m3u8';

      await db.replaceChannels(playlistId: a, channels: [_ch(sharedUrl)]);
      await db.replaceChannels(playlistId: b, channels: [_ch(sharedUrl)]);

      await db.setPlaylistEnabled(a, enabled: false);
      await db.setPlaylistEnabled(b, enabled: false);

      expect(await db.channels(query: ''), isEmpty);
    });

    test('a channel is hidden after 3 failures in a row until reset', () async {
      final a = await db.upsertPlaylist(name: 'A', url: 'kivo://a');
      await db.replaceChannels(playlistId: a, channels: [_ch('u1'), _ch('u2')]);

      await db.recordChannelFailure('u1');
      await db.recordChannelFailure('u1');
      expect(await db.channels(query: ''), hasLength(2));

      await db.recordChannelFailure('u1');
      final visible = await db.channels(query: '');
      expect(visible.map((c) => c.url), ['u2']);

      expect(await db.clearChannelFailure('u1'), isTrue);
      expect(await db.channels(query: ''), hasLength(2));
      expect(await db.clearChannelFailure('u1'), isFalse);

      for (var i = 0; i < 3; i++) {
        await db.recordChannelFailure('u2');
      }
      await db.clearChannelFailures();
      expect(await db.channels(query: ''), hasLength(2));
    });

    test(
      'an unavailable source hides its channels until it recovers',
      () async {
        final a = await db.upsertPlaylist(name: 'A', url: 'kivo://a');
        await db.replaceChannels(playlistId: a, channels: [_ch('u1')]);

        expect(await db.setPlaylistAvailable(a, available: false), isTrue);
        expect(await db.setPlaylistAvailable(a, available: false), isFalse);
        expect(await db.channels(query: ''), isEmpty);
        expect((await db.playlists()).single.available, isFalse);

        await db.setPlaylistAvailable(a, available: true);
        expect(await db.channels(query: ''), hasLength(1));
      },
    );

    test('a playlist dropping a shared URL from its own list does not affect '
        'the other playlist still listing it', () async {
      final a = await db.upsertPlaylist(name: 'A', url: 'kivo://a');
      final b = await db.upsertPlaylist(name: 'B', url: 'kivo://b');
      const sharedUrl = 'https://cdn.example/shared.m3u8';

      await db.replaceChannels(playlistId: a, channels: [_ch(sharedUrl)]);
      await db.replaceChannels(playlistId: b, channels: [_ch(sharedUrl)]);

      // B's next refresh no longer includes the shared URL.
      await db.replaceChannels(playlistId: b, channels: const []);

      expect(
        await db.channels(query: ''),
        hasLength(1),
        reason: 'A still lists it and is enabled',
      );

      await db.setPlaylistEnabled(a, enabled: false);
      expect(
        await db.channels(query: ''),
        isEmpty,
        reason: 'B no longer lists it, so no enabled playlist does',
      );
    });

    test(
      'the owner dropping a shared URL preserves the channel and its history',
      () async {
        final a = await db.upsertPlaylist(name: 'A', url: 'kivo://a');
        final b = await db.upsertPlaylist(name: 'B', url: 'kivo://b');
        const url = 'https://cdn.example/shared.m3u8';
        await db.replaceChannels(playlistId: a, channels: [_ch(url)]);
        await db.replaceChannels(playlistId: b, channels: [_ch(url)]);
        await db.setFavorite(url, true);
        await db.markWatched(url);

        await db.replaceChannels(playlistId: a, channels: const []);

        final channel = (await db.channels()).single;
        expect(channel.url, url);
        expect(channel.playlistId, b);
        expect(channel.isFavorite, isTrue);
        expect((await db.recentlyWatched()).single.url, url);

        await db.replaceChannels(playlistId: b, channels: const []);
        expect(await db.channels(), isEmpty);
        expect(await db.recentlyWatched(), isEmpty);
      },
    );

    test('unrelated, non-shared channels are unaffected', () async {
      final a = await db.upsertPlaylist(name: 'A', url: 'kivo://a');
      final b = await db.upsertPlaylist(name: 'B', url: 'kivo://b');

      await db.replaceChannels(
        playlistId: a,
        channels: [_ch('https://a.example/1', name: 'A1')],
      );
      await db.replaceChannels(
        playlistId: b,
        channels: [_ch('https://b.example/1', name: 'B1')],
      );

      await db.setPlaylistEnabled(a, enabled: false);

      final found = await db.channels(query: '');
      expect(found, hasLength(1));
      expect(found.single.name, 'B1');
    });
  });

  group(
    'replaceChannels — unchanged rows skip the metadata rewrite (P1-2)',
    () {
      test('refresh reports changes only when the catalog changes', () async {
        final a = await db.upsertPlaylist(name: 'A', url: 'kivo://a');
        const url = 'https://a.example/1';
        Future<bool> refresh(String name) => db.replaceChannels(
          playlistId: a,
          channels: [_ch(url, name: name)],
        );

        expect(await refresh('X'), isTrue);
        await db.setFavorite(url, true);
        expect(await refresh('X'), isFalse);
        expect(await refresh('Y'), isTrue);

        final found = (await db.channels()).single;
        expect(found.name, 'Y');
        expect(found.isFavorite, isTrue);
      });
    },
  );
}
