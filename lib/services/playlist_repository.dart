import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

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

  /// Publishes a pending [bump] now.
  void flush() {
    if (!(_timer?.isActive ?? false)) return;
    _timer!.cancel();
    value++;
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
  //  groupsVersion ← source refreshes, _bumpAll
  final recentVersion = DebouncedVersion();
  final groupsVersion = DebouncedVersion();

  /// Bumped whenever the playlist list itself changes (toggle, availability).
  final playlistsVersion = DebouncedVersion();

  Future<void>? _bootstrapFuture;

  Future<void> bootstrap() => _bootstrapFuture ??= _bootstrap().onError(
    (Object error, StackTrace stack) {
      _bootstrapFuture = null;
      ErrorLog.instance.record('Bootstrap failed', error, stack);
      Error.throwWithStackTrace(error, stack);
    },
  );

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
    (
      name: 'Sports (IPTV-org)',
      url: 'https://iptv-org.github.io/iptv/categories/sports.m3u',
      defaultEnabled: false,
    ),
  ];

  /// Tetrasoft's channel list is bundled, but it only plays on its own
  /// network — probe the server so it's marked unavailable elsewhere.
  static Future<List<Channel>> _fetchTetrasoftChannels() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final req = await client.getUrl(Uri.parse('${IptvidnResolver.base}/'));
      await req.close().timeout(const Duration(seconds: 6));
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
    await _seedSources();
    _bumpAll();
    playlistsVersion.bump();
    // Cached channels are ready even if the background refresh fails.
    unawaited(
      refreshAll(force: false).catchError((Object error, StackTrace stack) {
        ErrorLog.instance.record('Startup refresh failed', error, stack);
        return false;
      }),
    );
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

  Future<bool>? _refreshing;
  final _sourceRefreshes = <int, Future<bool>>{};

  void _updateFetching() {
    final busy = _refreshing != null || _sourceRefreshes.isNotEmpty;
    // Publish what was fetched before reporting idle, so nothing sees an idle
    // repository with the old catalog or source availability.
    if (!busy) {
      groupsVersion.flush();
      playlistsVersion.flush();
    }
    isFetching.value = busy;
  }

  /// Re-fetches enabled sources. [force] = false (startup) skips fresh,
  /// available M3U lists. A forced wave also resets hidden-channel failures.
  /// False means at least one source's outcome could not be persisted.
  Future<bool> refreshAll({bool force = true}) async {
    if (_refreshing case final running?) {
      final stored = await running;
      if (!force) return stored;
    }
    final wave = _refreshing ??= _refreshAll(force).whenComplete(() {
      _refreshing = null;
      _updateFetching();
    });
    _updateFetching();
    return wave;
  }

  Future<bool> _refreshAll(bool force) async {
    if (force && await _db.clearChannelFailures()) _bumpAll();
    final enabled = (await _db.playlists()).where(
      (p) => p.enabled &&
          (force || p.isBuiltIn || !p.available || p.isStale(_staleAfter)),
    );
    final stored = await Future.wait(enabled.map(_queueSourceRefresh));
    return stored.every((result) => result);
  }

  Future<bool> _queueSourceRefresh(Playlist playlist) {
    final id = playlist.id;
    // Only competing work for the same playlist waits; the explicit re-enable
    // must persist its result after any older fetch for that playlist.
    final previous = _sourceRefreshes[id];
    late final Future<bool> pending;
    pending = (previous == null
        ? _refreshSource(playlist)
        : previous.then((_) => _refreshSource(playlist))).whenComplete(() {
      if (_sourceRefreshes[id] == pending) _sourceRefreshes.remove(id);
      _updateFetching();
    });
    _sourceRefreshes[id] = pending;
    _updateFetching();
    return pending;
  }

  /// True if the result was persisted, even if the source is unavailable.
  Future<bool> _refreshSource(Playlist p) async {
    List<Channel> channels;
    try {
      channels = await _fetcherFor(p)();
    } catch (e) {
      ErrorLog.instance.record('Refresh ${p.name} failed', e);
      channels = const [];
    }
    final available = channels.isNotEmpty;
    var changed = false;
    try {
      // Failed sources keep their stored channels but are hidden until recovery.
      if (available) {
        changed = await _db.replaceChannels(
          playlistId: p.id,
          channels: channels,
        );
      }
      if (await _db.setPlaylistAvailable(p.id, available: available)) {
        playlistsVersion.bump();
        changed = true;
      }
      return true;
    } catch (e, s) {
      ErrorLog.instance.record('Store ${p.name} failed', e, s);
      return false;
    } finally {
      if (changed) _bumpAll();
    }
  }

  // ── Queries ───────────────────────────────────────────────────────────────

  Future<List<Channel>> channels({
    String query = '',
    String? group,
    int? limit = 100,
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

  Future<List<Channel>> recentlyWatched() => _db.recentlyWatched();

  Future<DateTime?> lastWatchedAt() => _db.lastWatchedAt();

  Future<List<Playlist>> playlists() => _db.playlists();

  // ── Mutations ─────────────────────────────────────────────────────────────

  Future<void> setFavorite(Channel channel, bool favorite) =>
      _db.setFavorite(channel.url, favorite);

  /// Playback of [channel] failed; it's hidden after
  /// [DatabaseService.deadChannelThreshold] failures in a row.
  Future<void> recordChannelFailure(Channel channel) async {
    if (await _db.recordChannelFailure(channel.url)) _bumpAll();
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
  Future<bool> setPlaylistEnabled(
    int playlistId, {
    required bool enabled,
  }) async {
    await _db.setPlaylistEnabled(playlistId, enabled: enabled);
    _bumpAll();
    playlistsVersion.bump();
    if (!enabled) return true;
    final playlist = (await _db.playlists()).where((p) => p.id == playlistId).firstOrNull;
    return playlist != null && await _queueSourceRefresh(playlist);
  }

  void _bumpAll() {
    recentVersion.bump();
    groupsVersion.bump();
  }
}
