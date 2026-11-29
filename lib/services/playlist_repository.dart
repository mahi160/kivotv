import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/channel.dart';
import '../models/playlist.dart';
import '../core/db/database_service.dart';
import 'error_log.dart';
import 'iptvidn_resolver.dart';
import 'lantv_service.dart';
import 'playlist_service.dart';

/// A [ValueNotifier<int>] with a built-in 150 ms debounce. Rapid [bump]
/// calls coalesce into a single notification so downstream Riverpod providers
/// don't rebuild on every individual DB write during a batch refresh.
class DebouncedVersion extends ValueNotifier<int> {
  DebouncedVersion() : super(0);

  Timer? _timer;

  void bump() {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 150), () => value++);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

class PlaylistRepository {
  PlaylistRepository({DatabaseService? database})
    : _db = database ?? DatabaseService.instance;

  /// Injectable so tests can override with an in-memory stub instead of the
  /// hand-rolled [DatabaseService.instance] singleton.
  final DatabaseService _db;

  final ValueNotifier<bool> isFetching = ValueNotifier<bool>(false);

  // ── Granular version notifiers ────────────────────────────────────────────
  //  recentVersion ← markWatched
  //  favVersion    ← setFavorite, _bumpAll
  //  groupsVersion ← source refreshes, _bumpAll
  final favVersion = DebouncedVersion();
  final recentVersion = DebouncedVersion();
  final groupsVersion = DebouncedVersion();

  /// Bumped whenever the playlist list itself changes (toggle, availability).
  final playlistsVersion = DebouncedVersion();

  bool _bootstrapped = false;
  Future<void>? _bootstrapFuture;

  Future<void> bootstrap() {
    if (_bootstrapped) return Future.value();
    return _bootstrapFuture ??= _bootstrap();
  }

  /// Bump to re-run [_seedSources] on next launch (e.g. a source was renamed
  /// or added). Seeding only upserts rows; existing enabled states are kept.
  static const _seededKey = 'kivo_sources_seeded_v1';

  // ── Sources ───────────────────────────────────────────────────────────────
  // Every source the app ships. Built-ins (kivo://) have a dedicated fetcher;
  // M3U sources are fetched by URL. A fetch that throws or returns nothing
  // marks the source unavailable, which hides its channels until it recovers.

  static final _builtinSources =
      <
        ({
          String name,
          String url,
          bool defaultEnabled,
          Future<List<Channel>> Function() fetch,
        })
      >[
        (
          name: 'Tetrasoft',
          url: 'kivo://iptvidn',
          defaultEnabled: false,
          fetch: _fetchTetrasoftChannels,
        ),
        (
          name: 'Link3',
          url: 'kivo://lantv',
          defaultEnabled: true,
          fetch: LantvService.instance.fetchChannels,
        ),
      ];

  static const _m3uSources = [
    (
      name: 'Ultimate IPTV',
      url:
          'https://raw.githubusercontent.com/mahi160/iptv_list/refs/heads/main/Ultimate.m3u',
      defaultEnabled: true,
    ),
    (
      name: 'Bengali (IPTV-org)',
      url: 'https://iptv-org.github.io/iptv/languages/ben.m3u',
      defaultEnabled: false,
    ),
  ];

  /// Tetrasoft's channel list is bundled, but it only plays on its own
  /// network — probe the server so it's marked unavailable elsewhere.
  static Future<List<Channel>> _fetchTetrasoftChannels() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final req = await client.getUrl(Uri.parse('${IptvidnResolver.base}/'));
      await (await req.close().timeout(const Duration(seconds: 6))).drain();
    } finally {
      client.close(force: true);
    }
    final json = await rootBundle.loadString('assets/iptvidn_channels.json');
    final list = (jsonDecode(json) as List).cast<Map<String, dynamic>>();
    return [
      for (final m in list)
        Channel(
          id: m['id'] as String,
          name: m['name'] as String,
          url: m['url'] as String,
          logo: m['logo'] as String?,
          group: m['group'] as String?,
        ),
    ];
  }

  Future<List<Channel>> Function() _fetcherFor(Playlist p) {
    for (final s in _builtinSources) {
      if (s.url == p.url) return s.fetch;
    }
    return () => PlaylistService.instance.fetchChannels(url: p.url);
  }

  Future<void> _bootstrap() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!(prefs.getBool(_seededKey) ?? false)) {
        await _seedSources();
        await prefs.setBool(_seededKey, true);
      }
      _bumpAll();
      playlistsVersion.bump();
    } catch (e, s) {
      ErrorLog.instance.record('Bootstrap failed', e, s);
    } finally {
      _bootstrapped = true;
    }
    // Fire-and-forget: bootstrap returns quickly so the UI shows cached
    // channels while the network refresh runs in the background.
    unawaited(refreshAll(force: false));
  }

  /// Upserts a row for every shipped source (enabled state of existing rows
  /// is preserved). Channels are fetched by the refresh that follows.
  Future<void> _seedSources() async {
    for (final s in _builtinSources) {
      await _db.upsertPlaylist(
        name: s.name,
        url: s.url,
        defaultEnabled: s.defaultEnabled,
      );
    }
    for (final s in _m3uSources) {
      await _db.upsertPlaylist(
        name: s.name,
        url: s.url,
        defaultEnabled: s.defaultEnabled,
      );
    }
  }

  // ── Refresh ───────────────────────────────────────────────────────────────

  static const _staleAfter = Duration(hours: 24);

  Future<void>? _refreshing;

  /// Re-fetches enabled sources. [force] = false (startup) skips M3U lists
  /// that are fresh and available — they're large and change slowly. A forced
  /// call (Settings → Refresh now) also gives hidden dead channels another
  /// chance, and runs after any refresh already in flight.
  Future<void> refreshAll({bool force = true}) async {
    if (force) await _db.clearChannelFailures();
    final running = _refreshing;
    if (running != null) {
      await running;
      if (!force) return;
    }
    await (_refreshing ??= _refreshAll(
      force,
    ).whenComplete(() => _refreshing = null));
  }

  Future<void> _refreshAll(bool force) async {
    isFetching.value = true;
    try {
      final enabled = (await _db.playlists()).where(
        (p) =>
            p.enabled &&
            (force || p.isBuiltIn || !p.available || p.isStale(_staleAfter)),
      );
      // Network in parallel; each source's DB writes are serialized by
      // sqflite's transaction queue.
      await Future.wait(enabled.map(_refreshSource));
    } finally {
      isFetching.value = false;
    }
  }

  /// Fetches one source and records whether it worked. Never throws.
  Future<void> _refreshSource(Playlist p) async {
    List<Channel> channels;
    try {
      channels = await _fetcherFor(p)();
    } catch (e) {
      ErrorLog.instance.record('Refresh ${p.name} failed', e);
      channels = const [];
    }
    final available = channels.isNotEmpty;
    try {
      // Failed source keeps its stored channels (hidden via `available`) so
      // they reappear instantly once it is reachable again.
      if (available) {
        await _db.replaceChannels(playlistId: p.id, channels: channels);
      }
      if (available != p.available) {
        await _db.setPlaylistAvailable(p.id, available: available);
        playlistsVersion.bump();
      }
    } catch (e, s) {
      ErrorLog.instance.record('Store ${p.name} failed', e, s);
    }
    _bumpAll();
  }

  // ── Queries ───────────────────────────────────────────────────────────────

  Future<List<Channel>> channels({
    String query = '',
    String? group,
    int limit = 100,
    int offset = 0,
    bool sortAlpha = true,
  }) {
    return _db.channels(
      query: query,
      group: group,
      limit: limit,
      offset: offset,
      sortAlpha: sortAlpha,
    );
  }

  Future<List<MapEntry<String, List<Channel>>>> groupedChannels() =>
      _db.channelsByGroup();

  Future<List<Channel>> favoriteChannels() => _db.favoriteChannels();

  Future<List<Channel>> recentlyWatched() => _db.recentlyWatched();

  Future<DateTime?> lastWatchedAt() => _db.lastWatchedAt();

  Future<List<Playlist>> playlists() => _db.playlists();

  // ── Mutations ─────────────────────────────────────────────────────────────

  Future<void> setFavorite(Channel channel, bool favorite) async {
    await _db.setFavorite(channel.url, favorite);
    // Favorite state is shown across all sections (star badge on cards), so
    // we reload everything. setFavorite is a user action — frequency is low.
    _bumpAll();
  }

  /// Playback of [channel] failed; it's hidden after
  /// [DatabaseService.deadChannelThreshold] failures in a row.
  Future<void> recordChannelFailure(Channel channel) async {
    await _db.recordChannelFailure(channel.url);
    _bumpAll();
  }

  /// Playback of [channel] worked — resets its failure streak.
  Future<void> recordChannelSuccess(Channel channel) async {
    if (await _db.clearChannelFailure(channel.url)) _bumpAll();
  }

  Future<void> markWatched(Channel channel) async {
    await _db.markWatched(channel.url);
    // Only the "Recently watched" section changes — don't reload Favourites
    // or Groups (fires every time a channel starts playing).
    recentVersion.bump();
  }

  /// Toggles a source. Enabling one fetches it right away so its channels
  /// (or its unavailable state) show without waiting for a manual refresh.
  Future<void> setPlaylistEnabled(
    int playlistId, {
    required bool enabled,
  }) async {
    await _db.setPlaylistEnabled(playlistId, enabled: enabled);
    _bumpAll();
    playlistsVersion.bump();
    if (!enabled) return;
    final p = (await _db.playlists()).where((x) => x.id == playlistId);
    if (p.isNotEmpty) await _refreshSource(p.first);
  }

  void _bumpAll() {
    favVersion.bump();
    recentVersion.bump();
    groupsVersion.bump();
  }
}
