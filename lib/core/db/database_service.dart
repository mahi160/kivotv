import 'dart:math' as math;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../models/channel.dart';
import '../../models/playlist.dart';

class DatabaseService {
  DatabaseService._({this._testDbPath});

  static final DatabaseService instance = DatabaseService._();

  /// Isolated instance for tests — bypasses the app-wide singleton and its
  /// cached connection so each test gets its own database instead of sharing
  /// (and accumulating state in) [instance]'s. Defaults to an in-memory
  /// SQLite database, so tests never touch disk or leak into each other.
  @visibleForTesting
  factory DatabaseService.forTesting({String dbPath = ':memory:'}) =>
      DatabaseService._(testDbPath: dbPath);

  final String? _testDbPath;

  Database? _db;

  // Cached FTS availability — checked once on first search, then re-used.
  // null = not yet checked, true/false = result.
  bool? _ftsEnabled;

  Future<Database> get database async {
    final existing = _db;
    if (existing != null) return existing;

    final dbPath = _testDbPath ?? p.join(await getDatabasesPath(), 'kivo.db');
    final opened = await openDatabase(
      dbPath,
      version: 11,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys=ON'),
      onCreate: (db, _) => _createSchema(db),
      onUpgrade: (db, oldVersion, _) async {
        // v1 → v2: added is_pinned, is_broken, recently_watched table.
        // is_broken column stays in old DBs (can't DROP COLUMN in old SQLite)
        // but is no longer read or written by the app as of v4.
        if (oldVersion < 2) {
          await _addColumnIfMissing(
            db,
            'channels',
            'is_pinned',
            'INTEGER NOT NULL DEFAULT 0',
          );
          await _addColumnIfMissing(
            db,
            'channels',
            'is_broken',
            'INTEGER NOT NULL DEFAULT 0',
          );
          await db.execute('''
CREATE TABLE IF NOT EXISTS recently_watched (
  channel_url TEXT PRIMARY KEY,
  watched_at  INTEGER NOT NULL,
  FOREIGN KEY (channel_url) REFERENCES channels (url) ON DELETE CASCADE
)''');
          await db.execute(
            'CREATE INDEX IF NOT EXISTS idx_recent_watched_at'
            ' ON recently_watched(watched_at DESC)',
          );
        }
        // v2 → v3: added is_favorite.
        if (oldVersion < 3) {
          await _addColumnIfMissing(
            db,
            'channels',
            'is_favorite',
            'INTEGER NOT NULL DEFAULT 0',
          );
          await db.execute(
            'CREATE INDEX IF NOT EXISTS idx_channels_favorite'
            ' ON channels(is_favorite)',
          );
        }
        // v3 → v4: removed broken-channel tracking from the app layer.
        // The is_broken column is left in existing DBs but ignored.
        // Clear any leftover flags so those channels become visible again.
        if (oldVersion < 4) {
          await db.execute(
            'UPDATE channels SET is_broken = 0 WHERE is_broken = 1',
          );
        }
        // v4 → v5: composite index for the original guide's ORDER BY group_name,
        // name can use an index scan instead of sorting all rows in memory.
        // On a 10 k-channel playlist this eliminates the filesort on every
        // home-screen load.
        if (oldVersion < 5) {
          await db.execute(
            'CREATE INDEX IF NOT EXISTS idx_channels_group_name'
            ' ON channels(group_name COLLATE NOCASE, name COLLATE NOCASE)',
          );
        }
        // v5 → v6: FTS5 virtual table for fast full-text search.
        // Replaces the O(n) `LIKE '%query%'` scan (leading wildcard kills the
        // index) with an O(log n) FTS index query. The content table is backed
        // by `channels`, so it stores only the inverted index, not the text.
        // Requires SQLite 3.9+ / Android 7+. Gracefully skipped on older
        // devices — search falls back to LIKE automatically.
        if (oldVersion < 6) {
          try {
            await db.execute(_ftsCreateSql);
            // Populate the index from existing rows.
            await db.execute(
              "INSERT INTO channels_fts(channels_fts) VALUES('rebuild')",
            );
          } catch (_) {
            // FTS5 unavailable — hasFts() will return false and search
            // transparently falls back to the old LIKE path.
          }
        }
        // v6 → v7: FTS5 triggers — incremental index maintenance. Existing FTS
        // data stays valid; the triggers keep it in sync going forward so
        // replaceChannels no longer needs a full 'rebuild' after every write.
        if (oldVersion < 7) {
          final hasFts = (await db.rawQuery(
            "SELECT 1 FROM sqlite_master WHERE type='table' AND name='channels_fts' LIMIT 1",
          )).isNotEmpty;
          if (hasFts) {
            try {
              await db.execute(_ftsAiTriggerSql);
              await db.execute(_ftsAdTriggerSql);
              await db.execute(_ftsAuTriggerSql);
            } catch (_) {}
          }
        }
        // v7 → v8: source toggle — enabled column on playlists.
        if (oldVersion < 8) {
          await _addColumnIfMissing(
            db,
            'playlists',
            'enabled',
            'INTEGER NOT NULL DEFAULT 1',
          );
        }
        // v8 → v9: channel_playlists join table. `channels.url` is globally
        // UNIQUE and stays that way (one metadata row per URL, owned by
        // whichever playlist first stored it — see replaceChannels), but the
        // *same URL* can legitimately be listed by more than one playlist
        // (public IPTV lists overlap).
        // Before this table existed, a channel's visibility was tied only to
        // its single metadata owner's enabled state, so disabling the owner
        // hid the channel even if another enabled playlist also listed it.
        // channel_playlists records every (url, playlist_id) pair each
        // playlist's latest refresh actually saw, independent of metadata
        // ownership; _enabledFilter now checks this table instead of the
        // owner's playlist_id directly (see AUDIT.md P0-3).
        if (oldVersion < 9) {
          await db.execute(_channelPlaylistsCreateSql);
          await db.execute(_channelPlaylistsIndexSql);
          // Backfill: each existing row's current (single) owner becomes its
          // first membership entry. Any other playlist that also lists the
          // same url reclaims membership the next time it refreshes.
          await db.execute(
            'INSERT OR IGNORE INTO channel_playlists (channel_url, playlist_id)'
            ' SELECT url, playlist_id FROM channels',
          );
        }
        // v9 → v10: per-source availability (last refresh succeeded), and
        // drop sources removed from the app (dead upstream / not needed).
        if (oldVersion < 10) {
          await _addColumnIfMissing(
            db,
            'playlists',
            'available',
            'INTEGER NOT NULL DEFAULT 1',
          );
          await _retireLegacyPlaylists(db);
        }
        // v10 → v11: per-channel consecutive playback failures.
        if (oldVersion < 11) {
          await db.execute(_channelFailuresCreateSql);
        }
      },
    );
    _db = opened;
    // Best-effort performance tuning. Silently ignored on devices whose
    // SQLite build doesn't support WAL (returns 'delete' instead of 'wal')
    // or rejects cache_size — DB still works with default settings.
    try {
      await opened.rawQuery('PRAGMA journal_mode=WAL');
      await opened.execute('PRAGMA synchronous=NORMAL');
      await opened.execute('PRAGMA cache_size=-8000');
    } catch (_) {}
    return opened;
  }

  static const _remainingMemberships =
      'FROM channel_playlists WHERE channel_url = channels.url';

  Future<void> _retireLegacyPlaylists(Database db) async {
    const retiring = 'SELECT id FROM playlists WHERE url IN '
        "('kivo://tflix', 'kivo://streamcrichd', 'kivo://localiptv',"
        " 'kivo://footmad') OR url LIKE 'kivo://footmad/%'";
    // Drop every retiring membership before choosing a surviving owner, just
    // as a source refresh chooses from the memberships left after removal.
    // Re-parent in place so favourites and watch history aren't cascaded away.
    await db.execute(
      'DELETE FROM channel_playlists WHERE playlist_id IN ($retiring)',
    );
    await db.execute(
      'UPDATE channels SET playlist_id = '
      '(SELECT MIN(playlist_id) $_remainingMemberships) '
      'WHERE playlist_id IN ($retiring) '
      'AND EXISTS (SELECT 1 $_remainingMemberships)',
    );
    await db.execute('DELETE FROM playlists WHERE id IN ($retiring)');
  }

  Future<void> _createSchema(Database db) async {
    await db.execute('''
CREATE TABLE playlists (
  id                INTEGER PRIMARY KEY AUTOINCREMENT,
  name              TEXT    NOT NULL,
  url               TEXT    NOT NULL UNIQUE,
  last_refreshed_at INTEGER,
  enabled           INTEGER NOT NULL DEFAULT 1,
  available         INTEGER NOT NULL DEFAULT 1
)''');
    // is_pinned / is_broken were dropped from the app layer; new installs
    // never create those columns (legacy DBs keep them, harmlessly ignored).
    await db.execute('''
CREATE TABLE channels (
  id          TEXT    NOT NULL,
  playlist_id INTEGER NOT NULL,
  name        TEXT    NOT NULL,
  url         TEXT    NOT NULL UNIQUE,
  logo        TEXT,
  group_name  TEXT,
  search_text TEXT    NOT NULL,
  is_favorite INTEGER NOT NULL DEFAULT 0,
  FOREIGN KEY (playlist_id) REFERENCES playlists (id) ON DELETE CASCADE
)''');
    await db.execute('''
CREATE TABLE recently_watched (
  channel_url TEXT PRIMARY KEY,
  watched_at  INTEGER NOT NULL,
  FOREIGN KEY (channel_url) REFERENCES channels (url) ON DELETE CASCADE
)''');
    await db.execute(_channelPlaylistsCreateSql);
    await db.execute(_channelPlaylistsIndexSql);
    await db.execute(_channelFailuresCreateSql);
    await db.execute('CREATE INDEX idx_channels_name      ON channels(name)');
    await db.execute(
      'CREATE INDEX idx_channels_group     ON channels(group_name)',
    );
    // Composite index for ORDER BY group_name, name (home dashboard).
    await db.execute(
      'CREATE INDEX idx_channels_group_name'
      ' ON channels(group_name COLLATE NOCASE, name COLLATE NOCASE)',
    );
    await db.execute(
      'CREATE INDEX idx_channels_search    ON channels(search_text)',
    );
    await db.execute(
      'CREATE INDEX idx_channels_favorite  ON channels(is_favorite)',
    );
    await db.execute(
      'CREATE INDEX idx_recent_watched_at ON recently_watched(watched_at DESC)',
    );
    // FTS5 virtual table + sync triggers. Skipped gracefully when FTS5 is
    // unavailable (SQLite < 3.9 / Android < 7) — search falls back to LIKE.
    try {
      await db.execute(_ftsCreateSql);
      await db.execute(_ftsAiTriggerSql);
      await db.execute(_ftsAdTriggerSql);
      await db.execute(_ftsAuTriggerSql);
    } catch (_) {}
  }

  // Join table recording which playlists currently list which channel URLs —
  // see the v8 → v9 migration comment above for why this exists alongside
  // channels.playlist_id (metadata ownership vs. visibility).
  static const _channelPlaylistsCreateSql = '''
CREATE TABLE IF NOT EXISTS channel_playlists (
  channel_url TEXT    NOT NULL,
  playlist_id INTEGER NOT NULL,
  PRIMARY KEY (channel_url, playlist_id),
  FOREIGN KEY (channel_url) REFERENCES channels (url) ON DELETE CASCADE,
  FOREIGN KEY (playlist_id) REFERENCES playlists (id) ON DELETE CASCADE
)''';
  static const _channelPlaylistsIndexSql =
      'CREATE INDEX IF NOT EXISTS idx_channel_playlists_playlist'
      ' ON channel_playlists(playlist_id)';

  // Consecutive playback failures per channel url. Kept out of `channels` so
  // bumping a counter doesn't fire the FTS update trigger. No FK: an orphan
  // row is harmless and cleared by [clearChannelFailures].
  static const _channelFailuresCreateSql = '''
CREATE TABLE IF NOT EXISTS channel_failures (
  channel_url TEXT    PRIMARY KEY,
  count       INTEGER NOT NULL
)''';

  /// A channel with this many consecutive failures is hidden everywhere.
  static const deadChannelThreshold = 3;

  // FTS5 virtual table definition. Content table = channels, so FTS5 reads
  // the actual text by rowid from `channels` and stores only the index.
  static const _ftsCreateSql = '''
CREATE VIRTUAL TABLE IF NOT EXISTS channels_fts USING fts5(
  search_text,
  content='channels',
  content_rowid='rowid',
  tokenize='unicode61 remove_diacritics 1'
)''';

  // FTS5 content-table sync triggers. Keep these in sync with _createSchema.
  // INSERT: add new row to the FTS index.
  // DELETE: remove the row from the index.
  // UPDATE: remove old entry then add the new one (handles search_text changes).
  static const _ftsAiTriggerSql = '''
CREATE TRIGGER IF NOT EXISTS channels_ai AFTER INSERT ON channels BEGIN
  INSERT INTO channels_fts(rowid, search_text) VALUES (new.rowid, new.search_text);
END''';

  static const _ftsAdTriggerSql = '''
CREATE TRIGGER IF NOT EXISTS channels_ad AFTER DELETE ON channels BEGIN
  INSERT INTO channels_fts(channels_fts, rowid, search_text) VALUES('delete', old.rowid, old.search_text);
END''';

  static const _ftsAuTriggerSql = '''
CREATE TRIGGER IF NOT EXISTS channels_au AFTER UPDATE ON channels BEGIN
  INSERT INTO channels_fts(channels_fts, rowid, search_text) VALUES('delete', old.rowid, old.search_text);
  INSERT INTO channels_fts(rowid, search_text) VALUES (new.rowid, new.search_text);
END''';

  /// SQL fragment restricting channel rows to visible ones: listed by at
  /// least one enabled and available (last refresh succeeded) playlist, and
  /// not dead (see [deadChannelThreshold]). [prefix] is the table-alias
  /// dot-prefix for the `url` column being compared (e.g. `_enabledFilter('c.')` when the query
  /// aliases channels as `c`). Defaults to the real table name, `channels.`
  /// — NOT `''` — because the subquery's own `playlists` table also has a
  /// `url` column; a bare, unqualified `url` reference would resolve to
  /// `playlists.url` (the innermost matching scope) instead of correlating
  /// out to the intended channels row, silently matching nothing.
  ///
  /// A channel row's own `playlist_id` is only its *metadata owner* (see
  /// [replaceChannels]) — the same url can also be listed by other playlists
  /// via `channel_playlists`, and any one of them being enabled is enough to
  /// keep the channel visible. This is what stops disabling the metadata
  /// owner from hiding a url another enabled playlist also lists.
  static String _enabledFilter([String prefix = 'channels.']) =>
      'EXISTS (SELECT 1 FROM channel_playlists cp'
      ' JOIN playlists p ON p.id = cp.playlist_id'
      ' WHERE cp.channel_url = ${prefix}url'
      ' AND p.enabled = 1 AND p.available = 1)'
      ' AND NOT EXISTS (SELECT 1 FROM channel_failures f'
      ' WHERE f.channel_url = ${prefix}url'
      ' AND f.count >= $deadChannelThreshold)';

  /// True if the FTS5 table exists in this database (SQLite 3.9+ / Android 7+).
  /// Result is cached after the first check.
  Future<bool> _hasFts() async {
    if (_ftsEnabled != null) return _ftsEnabled!;
    final db = await database;
    final r = await db.rawQuery(
      "SELECT 1 FROM sqlite_master WHERE type='table' AND name='channels_fts' LIMIT 1",
    );
    return _ftsEnabled = r.isNotEmpty;
  }

  /// Converts user input into an FTS5 MATCH query with per-word prefix
  /// wildcards. Each space-separated token gets a trailing `*`, so typing
  /// "bbc" matches "BBC One", "BBC News", "BBC World", etc.
  /// Special FTS5 characters are neutralised by double-quoting each token.
  static String _ftsQuery(String input) {
    final tokens = input
        .trim()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        // Strip characters that have FTS5 syntax meaning outside quotes.
        .map((t) => t.replaceAll('"', ''))
        .where((t) => t.isNotEmpty)
        .map((t) => '"$t"*') // quoted token + prefix wildcard
        .toList();
    return tokens.join(' '); // implicit AND between tokens
  }

  Future<void> _addColumnIfMissing(
    Database db,
    String table,
    String column,
    String definition,
  ) async {
    final columns = await db.rawQuery('PRAGMA table_info($table)');
    final exists = columns.any((row) => row['name'] == column);
    if (!exists) {
      await db.execute('ALTER TABLE $table ADD COLUMN $column $definition');
    }
  }

  // ── Playlists ──────────────────────────────────────────────────────────────

  Future<void> setPlaylistEnabled(int id, {required bool enabled}) async {
    final db = await database;
    await db.update(
      'playlists',
      {'enabled': enabled ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<bool> setPlaylistAvailable(int id, {required bool available}) async {
    final db = await database;
    final value = available ? 1 : 0;
    final updated = await db.update(
      'playlists',
      {'available': value},
      where: 'id = ? AND available != ?',
      whereArgs: [id, value],
    );
    return updated > 0;
  }

  /// Upserts a playlist row's identity (name/url/enabled default).
  /// Does NOT touch [Playlist.lastRefreshedAt] — that column means "channels
  /// were last stored for this playlist" and is stamped only by
  /// [replaceChannels], which is the only place channels actually get
  /// written. Stamping it here (as this used to) marked a playlist "fresh"
  /// before any channel had been fetched, which broke the staleness check
  /// that gates auto-refresh.
  Future<int> upsertPlaylist({
    required String name,
    required String url,
    bool defaultEnabled =
        true, // only applied on INSERT; existing rows keep their enabled state
  }) async {
    final db = await database;
    await db.insert('playlists', {
      'name': name,
      'url': url,
      'enabled': defaultEnabled ? 1 : 0,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    await db.update(
      'playlists',
      {'name': name},
      where: 'url = ?',
      whereArgs: [url],
    );
    final rows = await db.query(
      'playlists',
      columns: ['id'],
      where: 'url = ?',
      whereArgs: [url],
      limit: 1,
    );
    return rows.single['id'] as int;
  }

  Future<List<Playlist>> playlists() async {
    final db = await database;
    final rows = await db.query(
      'playlists',
      orderBy: 'name COLLATE NOCASE ASC',
    );
    return rows.map(Playlist.fromDb).toList();
  }

  // ── Channels — replace (diff-upsert) ──────────────────────────────────────

  /// Reconciles a playlist's memberships and returns whether catalog rows
  /// changed, excluding the refresh timestamp.
  ///
  /// A URL keeps its metadata owner while that source still lists it. If the
  /// owner drops it, transfer ownership in place so history and favourites
  /// survive. Only dropping the final membership deletes the channel.
  Future<bool> replaceChannels({
    required int playlistId,
    required List<Channel> channels,
  }) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    return db.transaction((txn) async {
      final before = Sqflite.firstIntValue(
        await txn.rawQuery('SELECT total_changes()'),
      );
      final newUrls = {for (final c in channels) c.url};
      final existingMembership = await txn.query(
        'channel_playlists',
        columns: ['channel_url'],
        where: 'playlist_id = ?',
        whereArgs: [playlistId],
      );
      final staleMembership = [
        for (final row in existingMembership)
          if (!newUrls.contains(row['channel_url'] as String))
            row['channel_url'] as String,
      ];
      await _removeMemberships(txn, playlistId, staleMembership);

      // Two-step upsert compatible with all SQLite versions (no 3.24+ upsert
      // syntax needed). INSERT OR IGNORE adds new rows; UPDATE refreshes
      // metadata on existing rows. is_favorite is never touched by either.
      final batch = txn.batch();
      for (final channel in channels) {
        final data = channel.toDb(playlistId: playlistId);
        // Step 1: insert if not already present (conflict = skip).
        batch.rawInsert(
          'INSERT OR IGNORE INTO channels'
          ' (id, playlist_id, name, url, logo, group_name, search_text, is_favorite)'
          ' VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
          [
            data['id'],
            data['playlist_id'],
            data['name'],
            data['url'],
            data['logo'],
            data['group_name'],
            data['search_text'],
            data['is_favorite'],
          ],
        );
        // Only the owner can update metadata. Skip identical rows to avoid
        // rewriting the FTS index, and leave the user's favourite untouched.
        batch.rawUpdate(
          'UPDATE channels'
          ' SET id=?, name=?, logo=?, group_name=?, search_text=?'
          ' WHERE url=? AND playlist_id=?'
          ' AND (id IS NOT ? OR name IS NOT ? OR logo IS NOT ?'
          ' OR group_name IS NOT ? OR search_text IS NOT ?)',
          [
            data['id'],
            data['name'],
            data['logo'],
            data['group_name'],
            data['search_text'],
            data['url'],
            data['playlist_id'],
            data['id'],
            data['name'],
            data['logo'],
            data['group_name'],
            data['search_text'],
          ],
        );
        // Step 3: record this playlist's claim on the url regardless of who
        // owns its metadata (steps 1–2 above). Idempotent — the composite
        // PK already prevents duplicates and there's no metadata to refresh.
        batch.rawInsert(
          'INSERT OR IGNORE INTO channel_playlists (channel_url, playlist_id)'
          ' VALUES (?, ?)',
          [data['url'], playlistId],
        );
      }
      await batch.commit(noResult: true);
      final after = Sqflite.firstIntValue(
        await txn.rawQuery('SELECT total_changes()'),
      );

      // Stamp "refreshed now" only when channels were actually stored for
      // this playlist — same transaction, so a crash between the two can't
      // leave a stale timestamp paired with fresh data or vice versa.
      await txn.update(
        'playlists',
        {'last_refreshed_at': now},
        where: 'id = ?',
        whereArgs: [playlistId],
      );
      return before != after;
    });
  }

  Future<void> _removeMemberships(
    Transaction txn,
    int playlistId,
    List<String> staleUrls,
  ) async {
    const chunkSize = 500;
    for (var i = 0; i < staleUrls.length; i += chunkSize) {
      final slice = staleUrls.sublist(
        i,
        math.min(i + chunkSize, staleUrls.length),
      );
      final placeholders = List.filled(slice.length, '?').join(',');
      await txn.rawDelete(
        'DELETE FROM channel_playlists WHERE playlist_id = ?'
        ' AND channel_url IN ($placeholders)',
        [playlistId, ...slice],
      );
      await txn.rawDelete(
        'DELETE FROM channels WHERE url IN ($placeholders)'
        ' AND NOT EXISTS (SELECT 1 $_remainingMemberships)',
        slice,
      );
      await txn.rawUpdate(
        'UPDATE channels SET playlist_id = '
        '(SELECT MIN(playlist_id) $_remainingMemberships)'
        ' WHERE playlist_id = ? AND url IN ($placeholders)',
        [playlistId, ...slice],
      );
    }
  }

  // ── Channels — queries ─────────────────────────────────────────────────────

  Future<List<Channel>> channels({
    String query = '',
    String? group,
    int? limit = 100,
    int offset = 0,
    bool sortAlpha = true,
  }) async {
    final db = await database;
    final normalizedQuery = query.trim().toLowerCase();
    final where = <String>[];
    final args = <Object?>[];

    // Always restrict to channels listed by at least one enabled playlist.
    where.add(_enabledFilter());

    if (normalizedQuery.isNotEmpty) {
      final ftsQ = _ftsQuery(normalizedQuery);
      if (ftsQ.isEmpty) return []; // no valid tokens — bail early
      if (await _hasFts()) {
        // FTS5 prefix query: O(log n) index lookup instead of O(n) table scan.
        // rowid IN (subquery) is optimised by SQLite as a semi-join.
        where.add(
          'rowid IN (SELECT rowid FROM channels_fts WHERE channels_fts MATCH ?)',
        );
        args.add(ftsQ);
      } else {
        // Fallback for devices without FTS5 (SQLite < 3.9 / Android < 7).
        where.add(r"search_text LIKE ? ESCAPE '\'");
        args.add('%${_escapeLike(normalizedQuery)}%');
      }
    }

    if (group != null && group.isNotEmpty) {
      where.add('group_name = ?');
      args.add(group);
    }

    final rows = await db.query(
      'channels',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      // sortAlpha: group → name A–Z. Provider order: M3U insertion order (rowid).
      orderBy: sortAlpha
          ? 'group_name IS NULL, group_name COLLATE NOCASE ASC, '
                'name COLLATE NOCASE ASC'
          : 'rowid ASC',
      limit: limit,
      offset: offset == 0 ? null : offset,
    );
    return rows.map(Channel.fromDb).toList();
  }

  Future<List<Channel>> recentlyWatched({int limit = 12}) async {
    final db = await database;
    final rows = await db.rawQuery(
      '''
SELECT channels.*
FROM   recently_watched
JOIN   channels ON channels.url = recently_watched.channel_url
WHERE  ${_enabledFilter('channels.')}
ORDER  BY recently_watched.watched_at DESC
LIMIT  ?
''',
      [limit],
    );
    return rows.map(Channel.fromDb).toList();
  }

  // ── Mutations ──────────────────────────────────────────────────────────────

  Future<void> setFavorite(String channelUrl, bool favorite) async {
    final db = await database;
    await db.update(
      'channels',
      {'is_favorite': favorite ? 1 : 0},
      where: 'url = ?',
      whereArgs: [channelUrl],
    );
  }

  /// Returns true if this failure is the one that hid the channel.
  Future<bool> recordChannelFailure(String channelUrl) async {
    final db = await database;
    // Two-step upsert: no SQLite 3.24+ ON CONFLICT needed (see replaceChannels).
    return db.transaction((txn) async {
      await txn.rawInsert(
        'INSERT OR IGNORE INTO channel_failures (channel_url, count)'
        ' VALUES (?, 0)',
        [channelUrl],
      );
      await txn.rawUpdate(
        'UPDATE channel_failures SET count = count + 1 WHERE channel_url = ?',
        [channelUrl],
      );
      final crossed = await txn.query(
        'channel_failures',
        where: 'channel_url = ? AND count = ?',
        whereArgs: [channelUrl, deadChannelThreshold],
      );
      return crossed.isNotEmpty;
    });
  }

  /// Returns true if this brought a hidden channel back.
  Future<bool> clearChannelFailure(String channelUrl) async {
    final db = await database;
    return db.transaction((txn) async {
      final unhidden = await txn.delete(
        'channel_failures',
        where: 'channel_url = ? AND count >= ?',
        whereArgs: [channelUrl, deadChannelThreshold],
      );
      await txn.delete(
        'channel_failures',
        where: 'channel_url = ?',
        whereArgs: [channelUrl],
      );
      return unhidden > 0;
    });
  }

  Future<bool> clearChannelFailures() async {
    final db = await database;
    return db.transaction((txn) async {
      final unhidden = await txn.delete(
        'channel_failures',
        where: 'count >= ?',
        whereArgs: [deadChannelThreshold],
      );
      await txn.delete('channel_failures');
      return unhidden > 0;
    });
  }

  Future<void> markWatched(String channelUrl) async {
    final db = await database;
    await db.insert('recently_watched', {
      'channel_url': channelUrl,
      'watched_at': DateTime.now().millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // ── Helpers ────────────────────────────────────────────────────────────────

  /// Most-recent watch timestamp. Used by auto-open to skip resumption after
  /// a long idle period.
  Future<DateTime?> lastWatchedAt() async {
    final db = await database;
    final rows = await db.query(
      'recently_watched',
      columns: ['watched_at'],
      orderBy: 'watched_at DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return DateTime.fromMillisecondsSinceEpoch(rows.first['watched_at'] as int);
  }

  String _escapeLike(String input) => input
      .replaceAll(r'\', r'\\')
      .replaceAll('%', r'\%')
      .replaceAll('_', r'\_');
}
