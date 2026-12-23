import 'dart:async';

import 'package:flutter/material.dart';
import 'package:kivo/core/language.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kivo/core/db/database_service.dart';
import 'package:kivo/core/router/app_router.dart';
import 'package:kivo/core/theme/app_theme.dart';
import 'package:kivo/features/search/search_screen.dart';
import 'package:kivo/models/channel.dart';
import 'package:kivo/providers/channel_lineup_provider.dart';
import 'package:kivo/providers/dashboard_provider.dart';
import 'package:kivo/providers/repository_provider.dart';
import 'package:kivo/providers/sort_provider.dart';
import 'package:kivo/services/playlist_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/large_text.dart';

const _a = Channel(id: 'a', name: 'News Alpha', url: 'https://tv.example/a');
const _b = Channel(id: 'b', name: 'News Bravo', url: 'https://tv.example/b');

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final scale in largeTextScales) {
    for (final language in AppLanguage.values) {
      testWidgets('results fit ${language.name} text at $scale', (tester) async {
        await tester.runAsync(loadKivoFont);
        useTextScale(tester, scale);
        final (:db, repo: _, source: _) = await _mount(
          tester,
          size: const Size(800, 450),
          language: language,
          first: const [
            Channel(
              id: '1',
              name: 'News from Independent Television Bangladesh International',
              url: 'https://tv.example/long',
              group: 'Entertainment and culture',
            ),
            Channel(
              id: '2',
              name: 'News বাংলাদেশ টেলিভিশন চট্টগ্রাম আন্তর্জাতিক সম্প্রচার',
              url: 'https://tv.example/bangla',
              group: 'খবর',
            ),
          ],
        );
        await _search(tester, db);
        expect(tester.takeException(), isNull);
        expect(clippedText(tester), isEmpty);
        expect(
          find.textContaining('Independent Television').hitTestable(),
          findsOneWidget,
        );
      });
    }
  }

  testWidgets('an unchanged empty search can gain a visible match', (tester) async {
    final (:db, :repo, :source) = await _mount(tester);
    await _search(tester, db);
    expect(find.text('No channels found for “News”. Try a different name.'), findsOneWidget);

    await tester.runAsync(() => db.replaceChannels(playlistId: source, channels: [_a]));
    repo.groupsVersion.bump();
    await _settleRevision(tester, db);
    expect(find.text(_a.name).hitTestable(), findsOneWidget);
    expect(find.text('News'), findsOneWidget);
  });

  testWidgets('Back focuses the nearest surviving match when the opener vanished', (tester) async {
    final (:db, :repo, :source) = await _mount(tester, first: [_a], second: [_b]);
    await _search(tester, db);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.select);
    expect(find.text('Playing ${_a.name}'), findsOneWidget);

    await _hideSource(tester, db, repo, source);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(_a.name), findsNothing);
    expect(find.text(_b.name).hitTestable(), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.select);
    expect(find.text('Playing ${_b.name}'), findsOneWidget);
  });

  testWidgets('Back restores the same reference after the sort order changes', (tester) async {
    final (db: db, repo: _, source: _) = await _mount(tester, first: [_b, _a]);
    await _search(tester, db);
    final container = ProviderScope.containerOf(tester.element(find.byType(SearchScreen)), listen: false);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.select);
    expect(find.text('Playing ${_a.name}'), findsOneWidget);

    await tester.runAsync(() => container.read(sortAlphaProvider.notifier).set(false));
    await tester.pump();
    await _drainReads(tester, db);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text(_b.name)).dy, lessThan(tester.getTopLeft(find.text(_a.name)).dy));
    await _press(tester, LogicalKeyboardKey.select);
    expect(find.text('Playing ${_a.name}'), findsOneWidget);
  });

  testWidgets('a pending second page cannot mix rows into a newer result set', (tester) async {
    final channels = List.generate(65, (i) => Channel(
      id: '$i', name: 'News ${i.toString().padLeft(2, '0')}', url: 'https://tv.example/$i',
    ));
    final (:db, :repo, :source) = await _mount(tester, first: channels, second: [_b]);
    await _search(tester, db);
    expect(find.text(channels.first.name).hitTestable(), findsOneWidget);

    final scrolling = tester.state<ScrollableState>(find.byType(Scrollable).last);
    scrolling.position.jumpTo(scrolling.position.maxScrollExtent);
    await _drainReads(tester, db);
    expect(repo.pageCaptured.isCompleted, isTrue);

    await _hideSource(tester, db, repo, source);
    expect(find.text(_b.name).hitTestable(), findsOneWidget);
    repo.releasePage.complete();
    await tester.pumpAndSettle();
    expect(find.byWidgetPredicate((w) => w is Text && w.data?.startsWith('News ') == true), findsOneWidget);
    expect(find.text(_b.name).hitTestable(), findsOneWidget);
    expect(find.text('News'), findsOneWidget);
  });
}

Future<void> _hideSource(
  WidgetTester tester,
  DatabaseService db,
  PlaylistRepository repo,
  int id,
) async {
  await tester.runAsync(() async {
    final published = Completer<void>();
    void onVersion() => published.complete();
    repo.groupsVersion.addListener(onVersion);
    try {
      await repo.setPlaylistEnabled(id, enabled: false);
      await published.future.timeout(const Duration(seconds: 5));
    } finally {
      repo.groupsVersion.removeListener(onVersion);
    }
  });
  await tester.pump();
  await _drainReads(tester, db);
}

Future<void> _search(WidgetTester tester, DatabaseService db) async {
  await tester.enterText(find.byType(TextField), 'News');
  await tester.pump(const Duration(milliseconds: 250));
  await _drainReads(tester, db);
}

Future<void> _settleRevision(WidgetTester tester, DatabaseService db) async {
  await tester.pump(const Duration(milliseconds: 150));
  await _drainReads(tester, db);
}

Future<void> _drainReads(WidgetTester tester, DatabaseService db) async {
  await tester.runAsync(() => db.channels(query: 'News'));
  await tester.pumpAndSettle();
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

Future<({DatabaseService db, _HeldPageRepository repo, int source})> _mount(
  WidgetTester tester, {
  List<Channel> first = const [],
  List<Channel> second = const [],
  Size size = const Size(960, 540),
  AppLanguage language = AppLanguage.english,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final db = DatabaseService.forTesting();
  final repo = _HeldPageRepository(db);
  final container = ProviderContainer(overrides: [repositoryProvider.overrideWithValue(repo)]);
  final router = GoRouter(initialLocation: AppRoutes.search, routes: [
    GoRoute(path: AppRoutes.search, builder: (_, _) => const SearchScreen()),
    GoRoute(path: AppRoutes.player, builder: (_, state) {
      final request = state.extra as PlaybackRequest;
      return Scaffold(body: Text('Playing ${request.channel.name}'));
    }),
  ]);
  final source = await tester.runAsync(() async {
    final a = await db.upsertPlaylist(name: 'A', url: 'https://tv.example/a.m3u');
    final b = await db.upsertPlaylist(name: 'B', url: 'https://tv.example/b.m3u');
    await db.replaceChannels(playlistId: a, channels: first);
    await db.replaceChannels(playlistId: b, channels: second);
    await Future.wait([
      container.listen(recentProvider.future, (_, _) {}).read(),
      container.listen(channelLineupProvider.future, (_, _) {}).read(),
      container.listen(playlistsProvider.future, (_, _) {}).read(),
    ]);
    return a;
  });
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    if (!repo.releasePage.isCompleted) repo.releasePage.complete();
    router.dispose();
    container.dispose();
    repo.recentVersion.dispose();
    repo.groupsVersion.dispose();
    repo.playlistsVersion.dispose();
    await tester.runAsync(() async => (await db.database).close());
  });
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: LanguageScope(
      language: language,
      child: MaterialApp.router(theme: AppTheme.dark(), routerConfig: router),
    ),
  ));
  await tester.pumpAndSettle();
  return (db: db, repo: repo, source: source!);
}

// Hold only delivery of the real SQLite result so another catalog revision
// can finish first, with no fabricated pages or timing assumptions.
class _HeldPageRepository extends PlaylistRepository {
  _HeldPageRepository(DatabaseService db) : super(database: db);

  final pageCaptured = Completer<void>();
  final releasePage = Completer<void>();

  @override
  Future<List<Channel>> channels({
    String query = '', String? group, int? limit = 100, int offset = 0,
    bool sortAlpha = true,
  }) async {
    final page = await super.channels(query: query, group: group, limit: limit,
        offset: offset, sortAlpha: sortAlpha);
    if (query.isNotEmpty && offset > 0 && !pageCaptured.isCompleted) {
      pageCaptured.complete();
      await releasePage.future;
    }
    return page;
  }
}
