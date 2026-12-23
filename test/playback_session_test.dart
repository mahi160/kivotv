import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kivo/core/db/database_service.dart';
import 'package:kivo/features/player/playback_session.dart';
import 'package:kivo/models/channel.dart';
import 'package:kivo/services/playlist_repository.dart';
import 'package:media_kit/media_kit.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _a = Channel(id: 'a', name: 'A', url: 'https://example.com/a');
const _b = Channel(id: 'b', name: 'B', url: 'https://example.com/b');
const _c = Channel(id: 'c', name: 'C', url: 'https://example.com/c');

class _TestPlayer extends PlatformPlayer {
  _TestPlayer() : super(configuration: const PlayerConfiguration());

  final opened = StreamController<String>.broadcast();
  final openCalls = <String>[];
  Completer<void>? blockOpen;
  Future<void>? _opening;

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    if (playable is! Media) throw ArgumentError.value(playable);
    _opening = blockOpen?.future;
    state = state.copyWith(playing: play);
    playingController.add(play);
    openCalls.add(playable.uri);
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

  @override
  Future<void> play() async {
    state = state.copyWith(playing: true);
    playingController.add(true);
  }

  @override
  Future<void> pause() async {
    state = state.copyWith(playing: false);
    playingController.add(false);
  }

  void advance() {
    final position = state.position + const Duration(seconds: 1);
    state = state.copyWith(position: position);
    positionController.add(position);
  }

  void repeatPosition() => positionController.add(state.position);

  void fail() => errorController.add('Stream unavailable');

  void finish() {
    state = state.copyWith(playing: false, completed: true);
    completedController.add(true);
  }

  @override
  Future<void> dispose() async {
    await opened.close();
    await super.dispose();
  }
}

class _PendingResolution implements HttpClient {
  final requested = Completer<void>();
  final response = Completer<HttpClientRequest>();

  @override
  set connectionTimeout(Duration? value) {}

  @override
  Future<HttpClientRequest> getUrl(Uri url) {
    requested.complete();
    return response.future;
  }

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DatabaseService db;
  late PlaylistRepository repository;
  late _TestPlayer player;
  late PlaybackSession session;
  late Duration Function() elapsed;

  void useFakeTime(WidgetTester tester) {
    final start = tester.binding.clock.now();
    elapsed = () => tester.binding.clock.now().difference(start);
  }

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
    final clock = Stopwatch()..start();
    elapsed = () => clock.elapsed;
    session = PlaybackSession(
      repository: repository,
      initialChannel: _a,
      player: Player(platformPlayer: player),
      elapsed: () => elapsed(),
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
      for (final channel in [_a, _b]) {
        await db.recordChannelFailure(channel.url);
        await db.recordChannelFailure(channel.url);
      }
      await session.open(_a);
      expect(await db.recentlyWatched(), isEmpty);

      // Native playback can report playing=true for each of these dead opens.
      final opened = player.opened.stream.first;
      player.fail();
      expect(await opened, _b.url);
      player.fail();
      await Future<void>.delayed(Duration.zero);

      expect(player.openCalls, [_a.url, _b.url]);
      expect(session.error, PlaybackError.noWorkingChannel);
      expect(session.autoSkippedChannel, isNull);
      expect(player.state.playing, isFalse);
      expect(await db.recentlyWatched(), isEmpty);
      expect((await db.channels()).single.url, _b.url);
    },
  );

  test('an outside tune tries a lone favourite without changing recall', () async {
    session.zapListProvider = () => [_b];
    await session.open(_a);
    await session.open(_c);
    player.fail();
    await Future<void>.delayed(Duration.zero);
    expect(player.openCalls, [_a.url, _c.url, _b.url]);
    expect(session.error, isNull);
    session.recall();
    await Future<void>.delayed(Duration.zero);
    expect(player.openCalls, [_a.url, _c.url, _b.url, _a.url]);
    await db.channels();
  });

  test('empty zap list stops on the failed station without a skip toast', () async {
    session.zapListProvider = () => [];
    await session.open(_a);
    player.fail();
    await Future<void>.delayed(Duration.zero);
    expect(player.openCalls, [_a.url]);
    expect(session.error, PlaybackError.channelUnavailable);
    expect(session.autoSkippedChannel, isNull);
    await db.channels();
  });

  test('removal mid-chain leaves remaining untried channels eligible', () async {
    var candidates = [_a, _b, _c];
    session.zapListProvider = () => candidates;
    await session.open(_a);
    player.fail();
    await Future<void>.delayed(Duration.zero);
    expect(player.openCalls, [_a.url, _b.url]);
    candidates = [_c];
    player.fail();
    await Future<void>.delayed(Duration.zero);
    expect(player.openCalls, [_a.url, _b.url, _c.url]);
    player.fail();
    await Future<void>.delayed(Duration.zero);
    expect(session.error, PlaybackError.noWorkingChannel);
    expect(session.autoSkippedChannel, isNull);
    await db.channels();
  });

  test('healthy progress resets the failure lap', () async {
    await session.open(_a);
    player.fail();
    await Future<void>.delayed(Duration.zero);
    expect(player.openCalls, [_a.url, _b.url]);
    player.advance();
    await Future<void>.delayed(Duration.zero);
    expect((await db.recentlyWatched()).single.url, _b.url);
    player.finish();
    await Future<void>.delayed(Duration.zero);
    expect(player.openCalls, [_a.url, _b.url, _a.url]);
    player.fail();
    await Future<void>.delayed(Duration.zero);
    expect(player.openCalls, [_a.url, _b.url, _a.url]);
    expect(session.error, PlaybackError.noWorkingChannel);
    await db.channels();
  });

  test('backgrounding before the first tune still starts it on return', () async {
    session.suspend();
    await session.open(_a);
    expect(player.openCalls, isEmpty);
    session.resume();
    await Future<void>.delayed(Duration.zero);
    expect(player.openCalls, [_a.url]);
  });

  test('Play resumes paused media and retains pause through suspension', () async {
    await session.open(_a);
    await session.pause();
    expect(player.state.playing, isFalse);
    await session.play();
    expect(player.state.playing, isTrue);
    expect(player.openCalls, [_a.url]);

    await session.pause();
    session.suspend();
    await session.play();
    session.resume();
    await Future<void>.delayed(Duration.zero);
    expect(player.state.playing, isFalse);
    expect(player.openCalls, [_a.url]);
    await session.play();
    expect(player.openCalls, [_a.url, _a.url]);

    session.stop();
    session.suspend();
    session.resume();
    await Future<void>.delayed(Duration.zero);
    expect(player.state.playing, isFalse);
    expect(player.openCalls, [_a.url, _a.url]);
  });

  test('Stop supersedes a pending resolution without reopening or skipping', () async {
    final pending = _PendingResolution();
    const channel = Channel(id: 'test', name: 'Test', url: 'lantv://fixture');
    await HttpOverrides.runZoned(() async {
      final tuning = session.open(channel);
      await pending.requested.future.timeout(const Duration(seconds: 3));
      session.stop();
      pending.response.completeError(const SocketException('Fixture finished offline'));
      await tuning;
    }, createHttpClient: (_) => pending);
    expect(session.currentChannel.url, channel.url);
    expect(session.error, isNull);
    expect(player.openCalls, isEmpty);
    expect(player.state.playing, isFalse);
  });

  testWidgets('one deadline recovers a silent stall after genuine progress', (tester) async {
    useFakeTime(tester);
    await session.open(_a);
    await tester.pump(const Duration(seconds: 12));
    player.advance();
    await tester.pump();
    await tester.runAsync(() => db.recentlyWatched());
    await tester.pump(const Duration(seconds: 19));
    player.repeatPosition();
    await tester.pump();
    expect(player.openCalls, [_a.url]);
    await tester.pump(const Duration(seconds: 1));
    expect(player.openCalls, [_a.url, _b.url]);
    session.stop();
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('continuing playback and a deliberate pause do not recover', (tester) async {
    useFakeTime(tester);
    await session.open(_a);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(seconds: 10));
      player.advance();
      await tester.pump();
    }
    expect(player.openCalls, [_a.url]);
    await session.pause();
    await tester.pump(const Duration(seconds: 30));
    expect(player.openCalls, [_a.url]);
    expect(player.state.playing, isFalse);
    await session.play();
    expect(player.openCalls, [_a.url]);
    await tester.runAsync(() => db.recentlyWatched());
    session.stop();
    await tester.pump(const Duration(milliseconds: 150));
  });

  testWidgets('EOF recovers, competing signals recover once, and Stop ignores EOF', (tester) async {
    useFakeTime(tester);
    await session.open(_a);
    player.advance();
    await tester.pump();
    player.finish();
    await tester.pump();
    expect(player.openCalls, [_a.url, _b.url]);
    final watched = await tester.runAsync(() => db.recentlyWatched());
    expect(watched!.map((c) => c.url), [_a.url]);

    player.finish();
    player.fail();
    await tester.pump();
    expect(player.openCalls, [_a.url, _b.url]);
    expect(session.error, PlaybackError.noWorkingChannel);
    await session.open(_a);
    session.stop();
    player.finish();
    await tester.pump();
    expect(player.openCalls, [_a.url, _b.url, _a.url]);
    expect(session.error, isNull);
    await tester.pump(const Duration(seconds: 3));
    await tester.runAsync(() => db.channels());
  });

  test('a superseded open cannot mark or stop the next channel', () async {
    final gate = Completer<void>();
    player.blockOpen = gate;
    final firstOpened = player.opened.stream.first;
    final first = session.open(_a);
    await firstOpened;

    player.blockOpen = null;
    final second = session.open(_b);
    player.advance(); // Still A: B is waiting for the native stop.
    player.finish();
    player.fail();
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
