import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivo/core/db/database_service.dart';
import 'package:kivo/features/player/player_screen.dart';
import 'package:kivo/features/player/widgets/channel_list_panel.dart';
import 'package:kivo/features/player/widgets/player_overlay.dart';
import 'package:kivo/models/channel.dart';
import 'package:kivo/providers/audio_delay_provider.dart';
import 'package:kivo/providers/channel_lineup_provider.dart';
import 'package:kivo/providers/repository_provider.dart';
import 'package:kivo/services/playlist_repository.dart';
import 'package:kivo/services/player_tuning.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _lineup = [
  Channel(id: 'a', name: 'Alpha', url: 'https://tv.example/a'),
  Channel(id: 'b', name: 'Bravo', url: 'https://tv.example/b'),
  Channel(id: 'c', name: 'Charlie', url: 'https://tv.example/c'),
  Channel(id: 'd', name: 'Delta', url: 'https://tv.example/d'),
];

class _TestPlayer extends PlatformPlayer {
  _TestPlayer() : super(configuration: const PlayerConfiguration());

  final opened = <String>[];
  bool _loaded = false;

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    if (playable is! Media) throw ArgumentError.value(playable);
    opened.add(playable.uri);
    _loaded = true;
    _emitPlaying(play);
  }

  @override
  Future<void> stop() async {
    _loaded = false;
    state = PlayerState();
    playingController.add(false);
  }

  @override
  Future<void> play() async {
    if (_loaded) _emitPlaying(true);
  }

  @override
  Future<void> pause() async => _emitPlaying(false);

  @override
  Future<void> playOrPause() => state.playing ? pause() : play();

  void _emitPlaying(bool playing) {
    state = state.copyWith(playing: playing);
    playingController.add(playing);
  }

  // No native video surface in tests.
  @override
  Future<int> get handle => Completer<int>().future;
}

class _TestTuning implements PlayerTuning {
  _TestTuning({this.holdConfiguration, this.holdDelay});

  final Completer<void>? holdConfiguration;
  final Completer<void>? holdDelay;
  final calls = <String>[];
  void Function(double)? cacheCallback;

  @override
  Future<void> configure(Player player) async {
    calls.add('configure');
    await holdConfiguration?.future;
  }

  @override
  Future<void> applyAudioDelay(Player player, double seconds) async {
    calls.add('delay ${seconds.toStringAsFixed(3)}');
    await holdDelay?.future;
  }

  @override
  Future<void> observeCacheSpeed(Player player, void Function(double) onSample) async {
    calls.add('observe cache-speed');
    cacheCallback = onSample;
  }
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('number keys tune the lineup number while zapping Favourites', (
    tester,
  ) async {
    final [_, bravo, charlie, delta] = _lineup;
    await _mountPlayer(tester, delta, favouriteUrls: [delta.url, bravo.url]);
    String playing() =>
        tester.widget<PlayerOverlay>(find.byType(PlayerOverlay)).channel.name;
    expect(playing(), delta.name);
    expect(find.text('channel 4 of 4'), findsOneWidget);

    // Up follows Favourites, not the lineup (which would wrap to Alpha).
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(playing(), bravo.name);
    expect(find.text('channel 2 of 4'), findsOneWidget);

    // Charlie is not a favourite; its lineup number still tunes it.
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
    await tester.pump();
    expect(find.text(charlie.name), findsWidgets);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(playing(), charlie.name);
    expect(find.text('channel 3 of 4'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.digit9);
    await tester.pump();
    expect(find.text('No channel 9'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(playing(), charlie.name);

    // Let the deck hide, then Right opens the channel picker without
    // changing the Favourites zap scope, even while Charlie is playing.
    await tester.pump(const Duration(seconds: 5));
    await _press(tester, LogicalKeyboardKey.arrowRight);
    final panel = find.byType(ChannelListPanel);
    Finder visibleInPanel(String label) => find.descendant(
      of: panel,
      matching: find.text(label),
    ).hitTestable();
    void expectNumber(Channel channel, int number) {
      final name = visibleInPanel(channel.name);
      expect(name, findsOneWidget);
      final row = find.ancestor(of: name, matching: find.byType(Row)).first;
      expect(
        find.descendant(of: row, matching: find.text('$number')).hitTestable(),
        findsOneWidget,
      );
    }

    expect(visibleInPanel('Favourites'), findsOneWidget);
    expectNumber(delta, 4);
    expectNumber(bravo, 2);
    expect(visibleInPanel(charlie.name), findsNothing);
    expect(visibleInPanel('Alpha'), findsNothing);

    await _press(tester, LogicalKeyboardKey.arrowUp);
    await _press(tester, LogicalKeyboardKey.select);
    expect(visibleInPanel('All channels'), findsOneWidget);
    expectNumber(charlie, 3);
    expect(playing(), charlie.name);
  });

  testWidgets('reduced motion shows the channel list without a slide', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _mountPlayer(tester, _lineup.first);
    await tester.pump(const Duration(seconds: 5)); // Let the deck hide.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    final panel = find.byType(ChannelListPanel);
    final immediate = tester.getTopLeft(panel);
    await tester.pumpAndSettle();
    expect(immediate, tester.getTopLeft(panel));
    expect(immediate.dx, lessThan(960));
  });

  testWidgets('the channel list opens on the station now playing', (tester) async {
    final [alpha, bravo, ...] = _lineup;
    final player = await _mountPlayer(tester, alpha);
    await _press(tester, LogicalKeyboardKey.arrowUp);
    expect(player.opened.last, bravo.url);

    await _openPanel(tester);
    await _press(tester, LogicalKeyboardKey.select);
    expect(player.opened.last, bravo.url);
  });

  testWidgets('the channel list scrolls to a distant playing station', (tester) async {
    final lineup = [
      for (var i = 1; i <= 200; i++)
        Channel(id: '$i', name: 'Station ${'$i'.padLeft(3, '0')}', url: 'https://tv.example/$i'),
    ];
    final player = await _mountPlayer(tester, lineup.first, lineup: lineup);
    for (final key in [LogicalKeyboardKey.digit1, LogicalKeyboardKey.digit5,
        LogicalKeyboardKey.digit0, LogicalKeyboardKey.select]) {
      await _press(tester, key);
    }
    expect(player.opened.last, lineup[149].url);

    await _openPanel(tester);
    expect(_inPanel('Station 150'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.select);
    expect(player.opened.last, lineup[149].url);
  });

  testWidgets('All repopulates an empty Favourites list', (tester) async {
    final player = await _mountPlayer(tester, _lineup[2], favouriteUrls: []);
    await _openPanel(tester);
    expect(_inPanel('No channels available.'), findsOneWidget);

    await _press(tester, LogicalKeyboardKey.select); // All holds entry focus.
    expect(tester.takeException(), isNull);
    expect(_inPanel('All channels'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.select);
    expect(player.opened.last, _lineup.first.url);
  });

  testWidgets('All with no channels at all does not throw', (tester) async {
    await _mountPlayer(tester, _lineup.first, favouriteUrls: [], lineup: const []);
    await _openPanel(tester);
    await _press(tester, LogicalKeyboardKey.select);
    expect(tester.takeException(), isNull);
    expect(_inPanel('No channels available.'), findsOneWidget);
  });

  testWidgets('a station outside Favourites falls back to the first row', (tester) async {
    final [_, bravo, _, delta] = _lineup;
    final player = await _mountPlayer(tester, _lineup[2], favouriteUrls: [delta.url, bravo.url]);
    await _openPanel(tester);
    await _press(tester, LogicalKeyboardKey.select);
    expect(player.opened.last, delta.url);
  });

  testWidgets('dedicated media keys and deck OK preserve playback intent', (tester) async {
    final channel = _lineup.first;
    final player = await _mountPlayer(tester, channel);
    expect(player.state.playing, isTrue);
    for (var i = 0; i < 2; i++) {
      await _press(tester, LogicalKeyboardKey.mediaPlay);
      expect(player.state.playing, isTrue);
    }
    for (var i = 0; i < 2; i++) {
      await _press(tester, LogicalKeyboardKey.mediaPause);
      expect(player.state.playing, isFalse);
    }
    await _press(tester, LogicalKeyboardKey.mediaPlay);
    expect(player.state.playing, isTrue);
    expect(player.opened, [channel.url]);

    for (final play in [LogicalKeyboardKey.mediaPlay, LogicalKeyboardKey.select]) {
      await _press(tester, LogicalKeyboardKey.mediaStop);
      expect(player.state.playing, isFalse);
      await _press(tester, play);
      expect(player.state.playing, isTrue);
    }
    expect(player.opened, List.filled(3, channel.url));
  });

  for (final duringConfiguration in [true, false]) {
    testWidgets('route exit cancels setup during ${duringConfiguration ? 'configuration' : 'audio delay'}', (tester) async {
      final gate = Completer<void>();
      final tuning = _TestTuning(
        holdConfiguration: duringConfiguration ? gate : null,
        holdDelay: duringConfiguration ? null : gate,
      );
      final player = await _mountPlayer(tester, _lineup.first, tuning: tuning);
      expect(tuning.calls, duringConfiguration ? ['configure'] : ['configure', 'delay 0.000']);
      await tester.pumpWidget(const SizedBox.shrink());
      gate.complete();
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(tuning.cacheCallback, isNull);
      expect(player.opened, isEmpty);
    });
  }

  testWidgets('saved delay precedes playback and disposed cache samples are ignored', (tester) async {
    SharedPreferences.setMockInitialValues({'kivo_audio_delay_secs': 0.4});
    final gate = Completer<void>();
    final tuning = _TestTuning(holdDelay: gate);
    final player = await _mountPlayer(tester, _lineup.first, tuning: tuning);
    expect(tuning.calls, ['configure', 'delay 0.400']);
    expect(player.opened, isEmpty);
    gate.complete();
    await tester.pump();
    expect(player.opened, [_lineup.first.url]);
    expect(tuning.calls, ['configure', 'delay 0.400', 'observe cache-speed']);
    final container = ProviderScope.containerOf(tester.element(find.byType(PlayerScreen)), listen: false);
    await container.read(audioDelayProvider.notifier).set(-0.2);
    expect(tuning.calls.where((c) => c.startsWith('delay')), ['delay 0.400', 'delay -0.200']);
    final callback = tuning.cacheCallback!;
    await tester.pumpWidget(const SizedBox.shrink());
    callback(64);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _openPanel(WidgetTester tester) async {
  // Right opens the picker once the deck has hidden.
  await tester.pump(const Duration(seconds: 5));
  await _press(tester, LogicalKeyboardKey.arrowRight);
}

Finder _inPanel(String label) => find
    .descendant(of: find.byType(ChannelListPanel), matching: find.text(label))
    .hitTestable();

Future<_TestPlayer> _mountPlayer(
  WidgetTester tester,
  Channel initial, {
  List<Channel> lineup = _lineup,
  List<String>? favouriteUrls,
  PlayerTuning tuning = const PlayerTuning(),
}) async {
  await tester.binding.setSurfaceSize(const Size(960, 540));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  // Wakelock has no platform side in tests; acknowledge its toggle call.
  const wakelock =
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle';
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMessageHandler(
    wakelock,
    (_) async => const StandardMessageCodec().encodeMessage(<Object?>[]),
  );
  addTearDown(() => messenger.setMockMessageHandler(wakelock, null));
  final db = DatabaseService.forTesting();
  final container = ProviderContainer(
    overrides: [
      repositoryProvider.overrideWithValue(PlaylistRepository(database: db)),
    ],
  );
  await tester.runAsync(() async {
    final playlist = await db.upsertPlaylist(
      name: 'Example TV',
      url: 'https://tv.example/playlist',
    );
    await db.replaceChannels(playlistId: playlist, channels: lineup);
    await container.listen(channelLineupProvider.future, (_, _) {}).read();
  });
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await tester.runAsync(() async => (await db.database).close());
  });

  final player = _TestPlayer();
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: PlayerScreen(
          channel: initial,
          favouriteUrls: favouriteUrls,
          player: Player(platformPlayer: player),
          tuning: tuning,
        ),
      ),
    ),
  );
  await tester.pump();
  return player;
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}
