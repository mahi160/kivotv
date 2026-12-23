import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kivo/core/db/database_service.dart';
import 'package:kivo/core/theme/app_colors.dart';
import 'package:kivo/core/widgets/channel_card.dart';
import 'package:kivo/core/widgets/channel_logo.dart';
import 'package:kivo/features/home/home_screen.dart';
import 'package:kivo/main.dart';
import 'package:kivo/models/channel.dart';
import 'package:kivo/providers/bootstrap_provider.dart';
import 'package:kivo/providers/channel_lineup_provider.dart';
import 'package:kivo/providers/dashboard_provider.dart';
import 'package:kivo/providers/repository_provider.dart';
import 'package:kivo/services/playlist_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/large_text.dart';

void main() {
  testWidgets('initials fallback tint is stable and varies by channel name', (
    tester,
  ) async {
    Widget logo(String name) => MaterialApp(
      theme: ThemeData(
        brightness: Brightness.dark,
        extensions: [KivoPalette.jamun.dark],
      ),
      home: Scaffold(
        body: SizedBox(
          width: 220,
          child: LogoCard(logoUrl: null, name: name),
        ),
      ),
    );

    await tester.pumpWidget(logo('Deepto TV'));
    final deepto = tester.widget<ColoredBox>(
      find.descendant(
        of: find.byType(LogoCard),
        matching: find.byType(ColoredBox),
      ).first,
    );
    expect(find.text('DT'), findsOneWidget);
    await tester.pumpWidget(logo('Duronto TV'));
    final duronto = tester.widget<ColoredBox>(
      find.descendant(
        of: find.byType(LogoCard),
        matching: find.byType(ColoredBox),
      ).first,
    );
    expect(duronto.color, isNot(deepto.color));
    await tester.pumpWidget(logo('Deepto TV'));
    final repeated = tester.widget<ColoredBox>(
      find.descendant(
        of: find.byType(LogoCard),
        matching: find.byType(ColoredBox),
      ).first,
    );
    expect(repeated.color, deepto.color);
  });

  testWidgets('OK opens the focused channel card', (tester) async {
    var opened = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (context) => SizedBox(
                width: 220,
                // The height the home grid gives a tile this wide.
                height: channelCardHeight(context, 220),
                child: ChannelCard(
                  channel: const Channel(id: '1', name: 'Star Jalsha', url: ''),
                  autofocus: true,
                  onTap: () => opened = true,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.select);

    expect(opened, isTrue);
  });

  testWidgets('shows splash while bootstrapping', (tester) async {
    final startup = Completer<void>();
    await tester.pumpWidget(ProviderScope(
      overrides: [bootstrapProvider.overrideWith((_) => startup.future)],
      child: const KivoApp(),
    ));

    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('Starting up…'), findsOneWidget);
  });

  testWidgets('the app shell renders system text enlarged and reachable', (
    tester,
  ) async {
    await tester.runAsync(loadKivoFont);
    await tester.binding.setSurfaceSize(const Size(800, 450));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    Future<double> retryHeight(double scale) async {
      useTextScale(tester, scale);
      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey(scale),
          retry: (_, _) => null,
          overrides: [
            bootstrapProvider.overrideWith(
              (_) async => throw StateError('fixture'),
            ),
          ],
          child: const KivoApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(clippedText(tester), isEmpty);
      expect(find.text('Retry').hitTestable(), findsOneWidget);
      return tester.getSize(find.text('Retry')).height;
    }

    final normal = await retryHeight(1);
    expect(await retryHeight(1.5), greaterThan(normal * 1.3));
  });

  testWidgets('focused Retry opens the cached guide after local startup fails', (tester) async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    SharedPreferences.setMockInitialValues({});
    final db = DatabaseService.forTesting();
    final repository = PlaylistRepository(database: db);
    final container = ProviderContainer(overrides: [
      repositoryProvider.overrideWithValue(repository),
    ]);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      repository.recentVersion.dispose();
      repository.groupsVersion.dispose();
      repository.playlistsVersion.dispose();
      repository.isFetching.dispose();
      await tester.runAsync(() async => (await db.database).close());
    });

    await tester.runAsync(() async {
      final cache = await db.upsertPlaylist(name: 'Local cache', url: 'https://tv.example/playlist');
      await db.replaceChannels(playlistId: cache, channels: const [
        Channel(id: 'cached', name: 'Cached News', url: 'https://tv.example/news'),
      ]);
      await (await db.database).execute('''
CREATE TRIGGER seed_blocked BEFORE INSERT ON playlists
BEGIN SELECT RAISE(ABORT, 'fixture: private database detail'); END
''');
      await expectLater(container.read(bootstrapProvider.future), throwsA(isA<DatabaseException>()));
      await (await db.database).execute('DROP TRIGGER seed_blocked');
    });
    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const KivoApp()));
    await tester.pumpAndSettle();
    final retry = find.text('Retry');
    expect(retry, findsOneWidget);
    expect(Focus.of(tester.element(retry)).hasPrimaryFocus, isTrue);
    expect(find.textContaining('private database detail'), findsNothing);
    expect(find.byType(HomeScreen), findsNothing);

    await tester.runAsync(() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await container.read(bootstrapProvider.future).timeout(const Duration(seconds: 5));
      final lineup = container.listen(channelLineupProvider.future, (_, _) {});
      final recent = container.listen(recentProvider.future, (_, _) {});
      final playlists = container.listen(playlistsProvider.future, (_, _) {});
      await Future.wait([lineup.read(), recent.read(), playlists.read()]);
      if (repository.isFetching.value) {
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
      }
    });
    await tester.pumpAndSettle();
    expect(retry, findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('Cached News').hitTestable(), findsOneWidget);
  });
}
