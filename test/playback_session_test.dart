import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kivo/core/db/database_service.dart';
import 'package:kivo/features/player/playback_session.dart';
import 'package:kivo/models/channel.dart';
import 'package:kivo/services/playlist_repository.dart';
import 'package:media_kit/media_kit.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _a = Channel(id: 'a', name: 'A', url: 'https://example.com/a');
const _b = Channel(id: 'b', name: 'B', url: 'https://example.com/b');

class _TestPlayer extends PlatformPlayer {
  _TestPlayer() : super(configuration: const PlayerConfiguration());

  final opened = StreamController<String>.broadcast();
  Completer<void>? blockOpen;
  Future<void>? _opening;

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    if (playable is! Media) throw ArgumentError.value(playable);
    _opening = blockOpen?.future;
    state = state.copyWith(playing: play);
    playingController.add(play);
    opened.add(playable.uri);
    await _opening;
    _opening = null;
  }

  @override
  Future<void> stop() async {
    await _opening;
    state = PlayerState();
    playingController.add(false);
    positionController.add(Duration.zero);
  }

  void advance() {
    final position = state.position + const Duration(seconds: 1);
    state = state.copyWith(position: position);
    positionController.add(position);
  }

  void fail() => errorController.add('Stream unavailable');

  @override
  Future<void> dispose() async {
    await opened.close();
    await super.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DatabaseService db;
  late PlaylistRepository repository;
  late _TestPlayer player;
  late PlaybackSession session;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    db = DatabaseService.forTesting();
    final playlist = await db.upsertPlaylist(name: 'Live', url: 'kivo://live');
    await db.replaceChannels(playlistId: playlist, channels: [_a, _b]);
    repository = PlaylistRepository(database: db);
    player = _TestPlayer();
    session = PlaybackSession(
      repository: repository,
      initialChannel: _a,
      player: Player(platformPlayer: player),
    )..zapListProvider = () => [_a, _b];
  });

  tearDown(() async {
    session.dispose();
    await (await db.database).close();
    repository.recentVersion.dispose();
    repository.groupsVersion.dispose();
    repository.playlistsVersion.dispose();
  });

  test(
    'playing without progress does not mark busy streams as watched',
    () async {
      await db.recordChannelFailure(_a.url);
      await db.recordChannelFailure(_a.url);
      await session.open(_a);
      expect(await db.recentlyWatched(), isEmpty);

      // Native playback can report playing=true for each of these dead opens.
      for (final next in [_b, _a]) {
        final opened = player.opened.stream.first;
        player.fail();
        expect(await opened, next.url);
      }
      player.fail();
      await Future<void>.delayed(Duration.zero);

      expect(session.error, PlaybackError.noWorkingChannel);
      expect(player.state.playing, isFalse);
      expect(await db.recentlyWatched(), isEmpty);
      expect((await db.channels()).single.url, _b.url);
    },
  );

  test('a superseded open cannot mark or stop the next channel', () async {
    final gate = Completer<void>();
    player.blockOpen = gate;
    final firstOpened = player.opened.stream.first;
    final first = session.open(_a);
    await firstOpened;

    player.blockOpen = null;
    final second = session.open(_b);
    player.advance(); // Still A: B is waiting for the native stop.
    await Future<void>.delayed(Duration.zero);
    expect(await db.recentlyWatched(), isEmpty);

    gate.complete();
    await Future.wait([first, second]);
    await Future<void>.delayed(Duration.zero);
    expect(player.state.playing, isTrue);
    expect(await db.recentlyWatched(), isEmpty);

    player.advance();
    await Future<void>.delayed(Duration.zero);
    expect((await db.recentlyWatched()).single.url, _b.url);
  });
}
