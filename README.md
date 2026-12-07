# Kivo

IPTV launcher for Android TV: a hardcoded set of playlists whose channels are
browsed, favourited, and played full-screen on a TV remote.

Built with Flutter, driven entirely by the D-pad — no pointer, no on-screen
back button, no assumption of a touchscreen anywhere in the app.

---

## What it does

Kivo isn't a bring-your-own-playlist app in the usual sense. It ships with a
curated set of live-TV sources baked in, seeds them on first launch, and keeps
them fresh in the background — the user's job is to browse, favourite, and
watch, not manage URLs.

- **Live TV guide** — press OK on **Watch again** to resume the last station,
  or browse **Favourites** and **Live channels** directly on Home. Select a
  group to filter the guide. Back from playback returns to the opening control.
- **Global search** — debounced, paginated, full-text across every channel.
- **Full-screen player** with:
  - auto-skip to the next channel on stream failure (404, refused, stalled
    >20s), with a brief "Skipped · X unavailable" toast, capped at one lap
    through the zap list so a dead playlist can't loop forever
  - one silent re-resolve before giving up, in case a mid-watch drop was
    actually a token expiring
  - proactive token refresh scheduled 60s before a resolved stream's expiry
  - live-edge drift tracking and a **Go live** button that appears when needed
  - a slide-in channel picker for browsing without leaving the stream. Press
    Right while the controls are hidden, or select Channels in the controls.
  - number keys jump to a channel by its position in the active list;
    `0` or the remote's Last key returns to the previous channel
  - per-user audio delay (A/V sync) for TVs/soundbars whose HDMI audio
    pipeline adds latency the player can't otherwise see
- **Favourites & watch history**, persisted per channel URL.
- **Per-source toggles** in Settings — disable a noisy source without
  deleting it; disabled sources vanish from every screen instantly. A source
  whose last refresh failed is marked *Unavailable* and its channels are
  hidden until a refresh succeeds.
- **Dead channels hide themselves** — a channel that fails 3 times in a row
  (counted only when it's the first failure in a chain, so a network outage
  doesn't bury everything) is hidden; Settings → Refresh now brings them
  back for another try.
- **Local error log** — crashes, stream failures and source refresh errors
  go to a small rotating file, no network involved:
  `adb pull /sdcard/Android/data/com.kivo.tv/files/kivo-errors.log`
- **Stops when you leave** — playback is stopped (not paused) when the app
  goes to the background and the channel reloads when you come back.
- **Dark / light theme**, alphabetical-vs-provider-order sort, all persisted.
- **Built to survive weak hardware**: tuned for 1 GB-RAM Android TV boxes —
  bounded demuxer buffers, MediaCodec direct rendering, capped image cache,
  paginated DB reads, debounced UI invalidation.

## Channel sources

Seeded automatically, individually toggleable in Settings. Built-ins are
refreshed every launch, M3U lists when older than 24 h; Settings → Refresh
now re-fetches everything:

| Source | What it is | Resolution |
|---|---|---|
| **Ultimate IPTV** / **Bengali (IPTV-org)** / **Sports (IPTV-org)** | Public M3U playlists | Direct — URL is already playable |
| **Tetrasoft** | A bundled channel list for the iptvidn.com network; unavailable elsewhere | `iptvidn://` — per-slug Flussonic token, rotates every play |
| **Link3** | A LAN-only "Live TV" panel (172.16.50.5); unavailable off that network | `lantv://` — `token.php` player page → tokenised Flussonic HLS (~3 h) |

A **channel reference** (the stable string stored as a channel's `url`, and
the key for favourites/history) is either already playable, or a
scheme-prefixed reference a **resolver** turns into a playable URL *at play
time* — because the underlying host, token, or DRM key is short-lived and
can't be precomputed. See `CONTEXT.md` for the full glossary.

### Adding your ISP's TV server

BDIX TV servers are usually reachable only from their own ISP's network, so
sources are added by contributors on that network. Ask a coding agent to run
the `add-bdix-source` skill (`.agents/skills/add-bdix-source/`): it probes
which listed servers your network reaches, reverses one into a source with
tests, and prepares a PR with the evidence a reviewer off your network needs.
Without an agent, `python3 .agents/skills/add-bdix-source/probe.py` still
lists the reachable servers.

## Architecture

```
lib/
  core/
    db/               DatabaseService — sqflite, FTS5 search w/ LIKE fallback,
                       versioned schema migrations
    router/            go_router routes (AppRoutes + currentRoutePath)
    theme/              AppColors (Palette bundle) · AppSpacing · AppTheme
    widgets/            ChannelCard · SettingsDrawer · FocusableTap (D-pad
                        focus/activate wrapper used by every tappable widget)
    image_cache_util.dart  UI-layer image-cache purge (kept out of the repo)
    back_guard.dart     Swallows duplicate KEYCODE_BACK from flaky TV firmware
  features/
    home/               Dashboard (Live / Favourites / Recent / Groups rows)
    search/              Debounced, paginated global search
    player/
      player_screen.dart     Screen-only state: overlay, sidebar, focus
      playback_session.dart  Player, stream resolution, watchdog, auto-skip,
                              re-resolve, expiry refresh — everything about
                              "playing one channel and zapping through a list"
      drift_tracker.dart      Live-edge drift + "playing for X" clock
      widgets/                Overlay, channel sidebar, status views
  models/               Channel · Playlist (both DB row ⇄ model, no ORM)
  providers/            Riverpod glue — see below
  services/
    playlist_repository.dart   Seeds/refreshes every source, owns the five
                                per-section version notifiers the dashboard
                                watches
    stream_resolver.dart       Dispatch table: reference → owning resolver
    *_resolver.dart            One resolver per scheme (iptvidn / lantv)
                                — pure parsers, unit-tested
    *_service.dart              One fetch-only service per source (lantv /
                                playlist M3U parser)
    player_tuning.dart          libmpv property tuning for low-end Android TV
                                SoCs (hwdec, cache bounds, A/V sync, DRM keys)
```

### Providers (Riverpod)

- `repositoryProvider` — the single app-wide `PlaylistRepository`.
- `bootstrapProvider` — one-time DB open + seed; gates the splash screen.
- `channel_lineup_provider.dart` — the shared, ordered lineup for Home and the
  player. Favourites and guide groups are derived from that lineup.
- `dashboard_provider.dart` — watch history and playlist metadata.
- `sortAlphaProvider`, `audioDelayProvider`, `themeModeProvider` — persisted
  user settings, all built on the shared `PersistedNotifier<T>` base
  (`providers/persisted_notifier.dart`): load-once-from-prefs, write-through
  on every change.
- `fetch_status_provider.dart` — `isFetchingProvider` / `fetchErrorProvider`,
  surfaced as the Settings "Updating channels…" spinner.

## Building

```bash
flutter pub get

# Debug (sideload)
flutter build apk

# Release (requires android/keystore.properties — see template)
flutter build apk --release
flutter build appbundle --release   # Play Store
```

### Keystore setup

```bash
keytool -genkey -v \
  -keystore android/kivo-release.jks \
  -alias kivo -keyalg RSA -keysize 2048 -validity 10000

cp android/keystore.properties.template android/keystore.properties
# fill in storePassword / keyAlias / keyPassword — storeFile stays
# "../kivo-release.jks" (resolved relative to android/app/)
```

### CI release

`.github/workflows/release.yml` builds signed, split-per-ABI release APKs on
every push to `prod` and attaches them to a GitHub Release. It needs four
repo secrets — `KEYSTORE_BASE64` (the `.jks` file, base64-encoded),
`KEYSTORE_PASSWORD`, `KEY_ALIAS`, `KEY_PASSWORD` — mirroring the same
`keystore.properties` fields used locally.

## Sideloading

```bash
adb connect <TV_IP>:5555
adb install build/app/outputs/flutter-apk/app-release.apk
```

(Enable **Settings → Device Preferences → Security & Restrictions → Unknown
sources** first.) `deploy.sh` wraps build + install + launch for the TV at a
fixed LAN IP.

## Tests

```bash
flutter test        # pure parsers/resolvers/models — no device needed
flutter analyze
```

Coverage is deliberately weighted toward the pure, network-independent logic
(M3U/resolver parsing, DB models, color tokens); anything that needs a live
`media_kit` player or a real SQLite file is exercised on-device instead.

## Credits

- Icons: [Reicon](https://reicon.dev) by Dev Chauhan, MIT licensed
  (`assets/licenses/LICENSE-Reicon.txt`). The icons the app uses are copied
  into `lib/core/widgets/app_icon.dart`.
- Fonts: Hind Siliguri and Galada, SIL Open Font License (`assets/fonts/`).

## Language

See `CONTEXT.md` for the project's controlled vocabulary — channel
reference, resolver, stream resolution, stream token, slug — so code,
comments, and commits stay consistent about what things are called.
