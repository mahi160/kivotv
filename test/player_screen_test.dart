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
import 'package:kivo/providers/channel_lineup_provider.dart';
import 'package:kivo/providers/repository_provider.dart';
import 'package:kivo/services/playlist_repository.dart';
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

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    state = state.copyWith(playing: play);
    playingController.add(play);
  }

  @override
  Future<void> stop() async {
    state = PlayerState();
    playingController.add(false);
  }

  // No native video surface in tests.
  @override
  Future<int> get handle => Completer<int>().future;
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
      await db.replaceChannels(playlistId: playlist, channels: _lineup);
      final lineup = container.listen(channelLineupProvider.future, (_, _) {});
      await lineup.read();
    });
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.runAsync(() async => (await db.database).close());
    });

    final [_, bravo, charlie, delta] = _lineup;
    String playing() =>
        tester.widget<PlayerOverlay>(find.byType(PlayerOverlay)).channel.name;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: PlayerScreen(
            channel: delta,
            // Favourites in their own order: Delta (4), then Bravo (2).
            favouriteUrls: [delta.url, bravo.url],
            player: Player(platformPlayer: _TestPlayer()),
          ),
        ),
      ),
    );
    await tester.pump();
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

    // The channel list numbers it the same.
    final row = find.ancestor(
      of: find.descendant(
        of: find.byType(ChannelListPanel),
        matching: find.text(charlie.name),
      ),
      matching: find.byType(Row),
    );
    expect(
      find.descendant(of: row.first, matching: find.text('3')),
      findsOneWidget,
    );
  });
}
