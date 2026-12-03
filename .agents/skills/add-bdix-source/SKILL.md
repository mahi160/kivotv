---
name: add-bdix-source
description: Add a BDIX ISP live-TV server reachable from the current network as a Kivo channel source, ready for a PR. Use when asked to add a BDIX, ISP, or LAN TV server as a source, or to find which TV servers this network can reach.
---

# Add a BDIX TV source

BDIX TV servers are run by Bangladeshi ISPs for their own customers. Most sit on
private IPs (`10.x`, `172.16–31.x`, `192.168.x`), so a server can only be
investigated from inside that ISP's network. That is why each contributor adds
the server their own network reaches. Kivo marks a source *unavailable* and
hides its channels on every other network, so a network-locked source is fine.

Worked example to copy: Link3, `lib/services/lantv_service.dart` +
`lib/services/lantv_resolver.dart` + `test/lantv_test.dart`.

## 1. Probe

```sh
python3 .agents/skills/add-bdix-source/probe.py        # --all adds the unreachable ones
```

It scrapes the community list
(<https://sites.google.com/view/bdixftpserverlist/live-tv-servers>) and prints
every server that answers, fastest first. A response under ~50 ms usually means
the server is on this ISP's network or its BDIX peering.

Done when: you have the probe table, plus the user's ISP (`curl -s ipinfo.io/org`).

## 2. Pick a candidate

Reject a server, and say why, when it is:

- already a Kivo source (grep its host under `lib/services/` and `assets/`)
- behind a login or subscription: 401/403, login form, pricing page
- dead: parked, "for sale", "Coming Soon", or `Redirecting...` with no player
- protected: stream URLs deliberately obfuscated or locked to the server's own
  site. Kivo only uses streams the server hands to any customer's player.

The user may name a server instead (e.g. the one their ISP runs). Check it
against the same list.

Done when: one candidate is chosen, or you've reported to the user that every
reachable server is rejected and why.

## 3. Reverse the server

Find two things: where the **channel list** comes from, and how **one channel
plays**.

- Server-rendered HTML: the index page holds channel cards (Link3's shape).
- SPA (`<div id="root">`, `/assets/index-*.js`): grep the bundle for the axios
  `baseURL`, API routes (`/api/...`, `live-tv`), and lazy chunk names, then
  fetch those chunks and look for the stream URL template (e.g.
  `stream/live.m3u8?id=`).
- Player page: follow one channel to its `.m3u8`. Note any `token=` query and
  its lifetime, and any required `Referer` or `User-Agent`.

Done when, for at least two channels: the m3u8 returns `#EXTM3U`, and one media
segment (or variant playlist) it lists returns 200. Capture a trimmed real
response for each parser you'll write; these become the test fixtures.

## 4. Pick the shape

Choose by how the stream URL behaves:

| Server gives you | Add |
|---|---|
| A ready `.m3u` playlist URL | One entry in `_m3uSources` in `lib/services/playlist_repository.dart` |
| A channel list with stable stream URLs | `<slug>_service.dart` whose `fetchChannels()` returns direct-URL channels, plus a `_builtinSources` entry |
| URLs that need a token or per-play request | That service emitting `<slug>://<id>` references, plus a `<slug>_resolver.dart` registered in `lib/services/stream_resolver.dart` |

Done when: the shape is chosen and the source name is the ISP's brand as users
know it (e.g. `Carnival`).

## 5. Implement

Mirror the Link3 files:

- `fetchChannels()` returns `const []` when the server is unreachable. That
  marks the source unavailable instead of surfacing an error.
- Parsers are static and pure (`parseIndex`, `parsePlayerPage`) so tests feed
  them fixtures without a network.
- Channel `id`s are prefixed with the slug and stable across refreshes:
  favourites and history key off the channel reference.
- Set `expiresAt` on `ResolvedStream` when the token's lifetime is known, so
  playback refreshes it early.
- Add a row to the **Channel sources** table in `README.md`. If the source
  introduces a new term, add it to `CONTEXT.md`.

Tests go in `test/<slug>_test.dart`, built on the captured fixtures: the parser
extracts every channel with the right reference, rejects a page without
channels, and the resolver matches only its own scheme.

Done when `flutter analyze --no-fatal-infos` and `flutter test` both pass.

## 6. Open the PR

Branch `source/<slug>`. Ask the user before committing and pushing. Use the
`pr` skill if available. The PR body carries the evidence a reviewer off that
network cannot reproduce:

- the ISP, and the probe line for the server
- channel count, and two channels whose m3u8 + segment returned 200
- the shape chosen and why (token lifetime, headers)
