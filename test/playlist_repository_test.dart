import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kivo/core/db/database_service.dart';
import 'package:kivo/models/channel.dart';
import 'package:kivo/services/playlist_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _ultimate = 'https://raw.githubusercontent.com/mahi160/iptv_list/refs/heads/main/Ultimate.m3u';
const _sports = 'https://iptv-org.github.io/iptv/categories/sports.m3u';
const _shipped = [
  'kivo://iptvidn',
  'kivo://lantv',
  _ultimate,
  'https://iptv-org.github.io/iptv/languages/ben.m3u',
  _sports,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late DatabaseService db;
  late List<Uri> requests;
  setUp(() {
    SharedPreferences.setMockInitialValues({'kivo_sources_seeded_v1': true});
    requests = [];
    db = DatabaseService.forTesting();
    addTearDown(() async => (await db.database).close());
  });

  Future<void> launch() async {
    final repository = PlaylistRepository(database: db);
    addTearDown(repository.recentVersion.dispose);
    addTearDown(repository.groupsVersion.dispose);
    addTearDown(repository.playlistsVersion.dispose);
    addTearDown(repository.isFetching.dispose);
    await _bootstrapOffline(repository, requests);
  }

  test('an old seeded install gains new sources without resetting its rows', () async {
    final link3 = await db.upsertPlaylist(
      name: 'Link3', url: 'kivo://lantv', defaultEnabled: false,
    );
    await db.setPlaylistAvailable(link3, available: false);
    final ultimate = await db.upsertPlaylist(name: 'Ultimate IPTV', url: _ultimate);
    await db.replaceChannels(playlistId: ultimate, channels: const [
      Channel(id: 'fixture', name: 'Fixture', url: 'https://tv.example/live'),
    ]);
    await db.upsertPlaylist(
      name: 'Tetrasoft', url: 'kivo://iptvidn', defaultEnabled: false,
    );
    final before = (await db.playlists()).singleWhere((p) => p.id == ultimate);

    for (var launchIndex = 0; launchIndex < 2; launchIndex++) {
      await launch();
      final rows = await db.playlists();
      expect(rows.map((p) => p.url), unorderedEquals(_shipped));
      final links = {for (final row in rows) row.url: row};
      expect(links[_sports]!.enabled, isFalse);
      expect(links['kivo://lantv']!.id, link3);
      expect(links['kivo://lantv']!.enabled, isFalse);
      expect(links['kivo://lantv']!.available, isFalse);
      expect(links[_ultimate]!.lastRefreshedAt, before.lastRefreshedAt);
      expect(links[_ultimate]!.enabled, isTrue);
      expect(links[_ultimate]!.available, isTrue);
      expect(requests, isEmpty);
    }
  });

  test('concurrent bootstrap shares a failed attempt and can retry', () async {
    final local = await db.database;
    await local.execute('''
CREATE TRIGGER seed_blocked BEFORE INSERT ON playlists
BEGIN SELECT RAISE(ABORT, 'fixture: local store unavailable'); END
''');
    final repository = PlaylistRepository(database: db);
    addTearDown(repository.recentVersion.dispose);
    addTearDown(repository.groupsVersion.dispose);
    addTearDown(repository.playlistsVersion.dispose);
    addTearDown(repository.isFetching.dispose);
    final transitions = <bool>[];
    repository.isFetching.addListener(() => transitions.add(repository.isFetching.value));

    final first = repository.bootstrap();
    expect(repository.bootstrap(), same(first));
    await expectLater(first, throwsA(isA<DatabaseException>()));
    expect(transitions, isEmpty, reason: 'failed local seed must not start a refresh');

    await local.execute('DROP TRIGGER seed_blocked');
    await local.insert('playlists', {'name': 'Link3', 'url': 'kivo://lantv', 'enabled': 0});
    await local.insert('playlists', {'name': 'Ultimate IPTV', 'url': _ultimate, 'enabled': 0});
    await _bootstrapOffline(repository, requests);
    expect((await db.playlists()).map((p) => p.url), unorderedEquals(_shipped));
    expect(transitions, [true, false]);
    expect(requests, isEmpty);
  });

  test('the built-in reachability probe does not wait for a body to end', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final headersSent = Completer<void>();
    server.listen((request) async {
      request.response.write('body still streaming');
      await request.response.flush();
      headersSent.complete();
      // The probe only needs a response; the origin never ends this body.
    });
    await db.upsertPlaylist(name: 'Tetrasoft', url: 'kivo://iptvidn');
    final repository = PlaylistRepository(database: db);
    addTearDown(repository.recentVersion.dispose);
    addTearDown(repository.groupsVersion.dispose);
    addTearDown(repository.playlistsVersion.dispose);
    await HttpOverrides.runWithHttpOverrides(() async {
      final refreshing = repository.refreshAll();
      await headersSent.future.timeout(const Duration(seconds: 5));
      await refreshing.timeout(const Duration(seconds: 2));
    }, _LoopbackOverride(server.port));
    expect(repository.isFetching.value, isFalse);
    expect((await db.playlists()).single.available, isTrue);
    expect(await db.channels(limit: 1), hasLength(1));
  });

  test('a probe that never sends headers clears busy and keeps its cache', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final sawRequest = Completer<void>();
    server.listen((_) => sawRequest.complete());
    final id = await db.upsertPlaylist(name: 'Tetrasoft', url: 'kivo://iptvidn');
    await db.replaceChannels(playlistId: id, channels: const [
      Channel(id: 'cached', name: 'Cached', url: 'https://tv.example/cached'),
    ]);
    final repository = PlaylistRepository(database: db);
    addTearDown(repository.recentVersion.dispose);
    addTearDown(repository.groupsVersion.dispose);
    addTearDown(repository.playlistsVersion.dispose);
    addTearDown(repository.isFetching.dispose);
    await HttpOverrides.runWithHttpOverrides(() async {
      final refreshing = repository.refreshAll();
      await sawRequest.future.timeout(const Duration(seconds: 5));
      expect(repository.isFetching.value, isTrue);
      expect(await refreshing.timeout(const Duration(seconds: 8)), isTrue);
    }, _LoopbackOverride(server.port));
    expect(repository.isFetching.value, isFalse);
    expect((await db.playlists()).single.available, isFalse);
    expect(await db.channels(), isEmpty);
    expect((await (await db.database).query('channels')).single['name'], 'Cached');
  });

  test('reenable queues behind an older refresh without blocking other sources', () async {
    final firstA = Completer<HttpResponse>();
    final secondA = Completer<HttpResponse>();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      if (request.uri.path == '/a') {
        (firstA.isCompleted ? secondA : firstA).complete(request.response);
      } else {
        await _respondWithChannel(request.response, 'B');
      }
    });
    final a = await db.upsertPlaylist(name: 'A', url: 'http://127.0.0.1:${server.port}/a');
    await db.upsertPlaylist(name: 'B', url: 'http://127.0.0.1:${server.port}/b');
    await db.replaceChannels(playlistId: a, channels: const [
      Channel(id: 'a', name: 'Cached A', url: 'https://tv.example/old'),
    ]);
    final repository = PlaylistRepository(database: db);
    addTearDown(repository.recentVersion.dispose);
    addTearDown(repository.groupsVersion.dispose);
    addTearDown(repository.playlistsVersion.dispose);
    addTearDown(repository.isFetching.dispose);
    await HttpOverrides.runWithHttpOverrides(() async {
      final bStored = _nextVersion(repository.groupsVersion);
      final wave = repository.refreshAll();
      final oldA = await firstA.future.timeout(const Duration(seconds: 5));
      await bStored;
      expect((await db.channels()).map((c) => c.name), contains('B'));

      await repository.setPlaylistEnabled(a, enabled: false);
      expect((await db.channels()).map((c) => c.name), ['B']);
      final togglePublished = _nextVersion(repository.playlistsVersion);
      final reenabled = repository.setPlaylistEnabled(a, enabled: true);
      await togglePublished;
      expect(secondA.isCompleted, isFalse, reason: 'the earlier A write is still pending');

      oldA.statusCode = HttpStatus.serviceUnavailable;
      await oldA.close();
      final newA = await secondA.future.timeout(const Duration(seconds: 5));
      await wave;
      expect(repository.isFetching.value, isTrue, reason: 'explicit A refresh is still pending');
      expect((await db.channels()).map((c) => c.name), ['B']);
      await _respondWithChannel(newA, 'A');
      await reenabled;
    }, _LoopbackOverride(server.port));
    final playlist = (await db.playlists()).first;
    expect(playlist.enabled, isTrue);
    expect(playlist.available, isTrue);
    expect((await db.channels()).map((c) => c.name), ['A', 'B']);
    expect(repository.isFetching.value, isFalse);
  });

  test('a failed catalog write reports failure even if availability was true', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) => _respondWithChannel(request.response, 'New'));
    final id = await db.upsertPlaylist(name: 'Local', url: 'http://127.0.0.1:${server.port}/playlist');
    await db.replaceChannels(playlistId: id, channels: const [
      Channel(id: 'original', name: 'Cached', url: 'https://tv.example/cached'),
    ]);
    await (await db.database).execute('''
CREATE TRIGGER store_blocked BEFORE UPDATE OF last_refreshed_at ON playlists
BEGIN SELECT RAISE(ABORT, 'fixture: disk write failed'); END
''');
    final repository = PlaylistRepository(database: db);
    addTearDown(repository.isFetching.dispose);
    await HttpOverrides.runWithHttpOverrides(
      () => expectLater(repository.refreshAll(), completion(false)),
      _LoopbackOverride(server.port),
    );
    expect(repository.isFetching.value, isFalse);
    expect((await db.playlists()).single.available, isTrue);
    expect((await db.channels()).single.name, 'Cached');
  });

  test('a restored seed preference cannot suppress sources in a fresh DB', () async {
    await launch();
    final rows = await db.playlists();
    expect(rows.map((p) => p.url), unorderedEquals(_shipped));
    expect(rows.singleWhere((p) => p.url == _sports).enabled, isFalse);
  });
}

Future<void> _bootstrapOffline(PlaylistRepository repository, List<Uri> requests) {
  return HttpOverrides.runZoned(() async {
    await repository.bootstrap();
    if (!repository.isFetching.value) return;
    final idle = Completer<void>();
    void onFetching() {
      if (!repository.isFetching.value) idle.complete();
    }
    repository.isFetching.addListener(onFetching);
    try {
      await idle.future.timeout(const Duration(seconds: 5));
    } finally {
      repository.isFetching.removeListener(onFetching);
    }
  }, createHttpClient: (_) => _OfflineClient(requests));
}

Future<void> _nextVersion(DebouncedVersion version) async {
  final changed = Completer<void>();
  void listener() => changed.complete();
  version.addListener(listener);
  try {
    await changed.future.timeout(const Duration(seconds: 5));
  } finally {
    version.removeListener(listener);
  }
}

Future<void> _respondWithChannel(HttpResponse response, String name) async {
  response.write('#EXTM3U\n#EXTINF:-1,$name\nhttps://tv.example/$name\n');
  await response.close();
}

class _LoopbackOverride extends HttpOverrides {
  _LoopbackOverride(this.port);
  final int port;

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)
        ..findProxy = ((_) => 'DIRECT')
        ..connectionFactory = (_, _, _) => Socket.startConnect(InternetAddress.loopbackIPv4, port);
}

class _OfflineClient implements HttpClient {
  _OfflineClient(this.requests);
  final List<Uri> requests;

  @override
  set connectionTimeout(Duration? value) {}

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    requests.add(url);
    throw const SocketException('Offline test fixture');
  }

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
