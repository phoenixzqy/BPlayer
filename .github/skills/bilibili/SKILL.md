---
name: bilibili
description: Design or implement Bilibili search, collection import, QR authentication, metadata, playback resolution, and authorized offline behavior for BPlayer. Use for every change that calls, models, stores, or tests Bilibili data.
---

# Bilibili integration

Treat Bilibili as an unstable provider boundary. The official Open Platform and
the consumer website APIs are different products; never present a
community-documented endpoint as an official public contract.

## Source hierarchy

Check current documentation before changing an endpoint or authentication flow:

1. [Bilibili Open Platform](https://open.bilibili.com/)
2. [Official documentation center](https://open.bilibili.com/doc)
3. [Bilibili user service terms](https://www.bilibili.com/blackboard/protocal/activity-1RIGA-C2-.html)
4. [Community API collection](https://github.com/bilibili-plugins/bilibili-api-collect)
5. [Community WBI signing notes](https://github.com/bilibili-plugins/bilibili-api-collect/blob/master/docs/misc/sign/wbi.md)
6. [Community QR login notes](https://github.com/bilibili-plugins/bilibili-api-collect/blob/master/docs/login/login_action/QR.md)

The community collection documents observed web behavior. It is useful
engineering evidence, but it grants neither API permission nor content rights.
Record the verification date in tests or provider documentation when behavior
depends on it.

## Current conclusions

- Public search and public metadata generally work without login.
- Community search response documentation reviewed 2026-09-21 exposes video
  play, favorite, danmaku, comment, duration, publication time, and creator ID
  fields on the existing result page. It does not expose creator follower or
  like counts. Show available result counters without per-result profile
  requests; do not expose the undocumented meaning of `rank_score`.
- Private favorites, personal collections, and better account-entitled playback
  require an authenticated session.
- Web QR login uses a generated QR URL and a polling key. On confirmation, keep
  the complete cookie jar plus the returned refresh token in secure storage.
- A live Windows probe on 2026-09-20 returned QR pages at
  `https://account.bilibili.com/h5/account-h5/auth/scan-web`; older community
  examples use `passport.bilibili.com`. Keep those exact HTTPS QR origins
  separate from the API cookie allowlist. Do not allow arbitrary subdomains,
  user information in the URL, or nonstandard ports.
- The important cookies include `SESSDATA`, `bili_jct`, `DedeUserID`, and
  `DedeUserID__ckMd5`. Treat all of them as secrets.
- Web endpoints do not require our own application key. Some requests require
  WBI parameters derived from current server-provided keys.
- Never copy Bilibili mobile or TV `appkey`/secret values into this project.
- Official Open Platform credentials require application registration and
  approval. A client secret must live on a backend, never in a shipped app.
- Playback URLs are short-lived CDN capabilities. Persist `bvid`, `cid`, page,
  and canonical source URL; resolve playback immediately before use.
- Audio-only playback selects an allowed representation from the DASH audio
  response. Do not assume requested quality, availability, or entitlement.
- Download support must not bypass DRM, payment, geographic, account, or
  provider download restrictions.
- Audio saving uses a separate `AuthorizedAudioDownloadResolver`, not playback
  availability. Community video `info.md`/`videostream_url.md` reviewed
  2026-09-21 describe `rights.download` as download permission; `no_cache` is
  uncertain, so require explicit false. Require fresh matching BV/CID,
  `state == 0`, `rights.download == 1`, explicit inactive paid/exclusive fields,
  and unprotected standard AAC DASH audio. Missing required fields fail closed.
  Recheck permission and resolve a new URL on every retry/resume; never persist
  capabilities or cookies. Do not add rights-zero overrides, fingerprint tricks,
  app secrets, scraping fallbacks, or external downloader runtimes.
- Playback mode resolution keeps audio as the default. Video selects only
  returned AVC, at most 720p/30fps, preferring baseline profile, plus audio from
  the same response. A saved audio copy must never satisfy video mode.
- Followed creators are account-scoped data, never a second local following
  system. Derive the owner from authenticated `/x/web-interface/nav`,
  then page `/x/relation/followings` (50/page). Creator videos use WBI-signed
  `/x/space/wbi/arc/search` (30/page); playlists use
  `/x/polymer/web-space/seasons_series_list` (20/page).
  Public creator metadata resolves from stable search-result `mid` values;
  the production app still requires a verified account workspace to browse it.
  Authenticated relationship status uses
  `GET /x/relation`; explicit follow/unfollow uses the CSRF-protected form POST
  `/x/relation/modify` with action 1 or 2. Mutation is single-flight, never
  automatic, and unfollow requires confirmation. These are community-observed
  consumer-web endpoints, not official Open Platform contracts.
  Community [relations](https://github.com/bilibili-plugins/bilibili-api-collect/blob/master/docs/user/relation.md),
  [space](https://github.com/bilibili-plugins/bilibili-api-collect/blob/master/docs/user/space.md),
  and [collections](https://github.com/bilibili-plugins/bilibili-api-collect/blob/master/docs/video/collection.md)
  documentation were checked on 2026-09-22; an authorized read-only Windows
  live probe was checked on 2026-09-20.
  The following endpoint exposes no keyword parameter (community contract
  checked 2026-12-13). Filter the bounded set of loaded pages locally. Keep
  cached pages in the verified account's workspace, show them before refreshing,
  and throttle automatic entry refreshes to five minutes. Cancel stale work
  and clear in-memory following/creator data when authentication scope changes.
- Explicit local creator favorites are separate from the following cache.
  Persist deliberately starred creator identities/display metadata,
  cap the list at 200, and keep these device-local bookmarks in the verified
  account's workspace. They survive logout but appear only after signing back
  into that account. Starring never calls follow/unfollow APIs.

## Provider boundaries

Keep these responsibilities separate:

```text
BilibiliSession
  QR login, cookie jar, refresh, logout, authenticated-user state

BilibiliSigner
  current WBI key retrieval, cache lifetime, canonical parameter signing

BilibiliCatalog
  search, video metadata, multipart pages, seasons, series, favorites

BilibiliPlaybackResolver
  fresh playback URL, allowed audio representation, backup URL, expiry retry

BilibiliImporter
  upstream source -> local album/track snapshot
```

Domain models must not expose raw provider JSON. Preserve unknown fields only in
test fixtures, not application state.

## Stable album model

A track stores a provider ID, `bvid`, `cid`, optional page number, canonical
source URL, cached display metadata, and an optional downloaded-asset reference.
It does not store an ephemeral URL as its source of truth.

Import rules:

- A video becomes one track unless it has multiple pages.
- A multipart video expands into ordered chapter tracks.
- A season, series, or favorites folder becomes an editable local snapshot.
- Refresh is explicit and must preserve user edits or present a merge decision.
- Source-sync albums retain canonical provenance and a complete upstream
  baseline. Reject incomplete/ambiguous snapshots and stale previews; commit
  baseline plus merged album atomically. Preserve local exclusions and edits,
  and require explicit choices for upstream removals or order replacement.
  Legacy albums without provenance must not guess their source. Applying sync
  retains active playback's existing queue until deliberate album replay.
- Removed, private, region-blocked, or entitlement-restricted items remain
  visible with an actionable unavailable state.

## Playback and download invariants

- Resolve late. Retry transient streaming failures up to three times with fresh
  URLs, waiting 2, 4, then 8 seconds. Restore the budget only after 30 seconds of
  uninterrupted playback progress; cancel pending waits on pause/stop/shutdown.
  Typed authentication, entitlement, and risk-control failures are not retryable.
- Preserve required request headers and HTTP range behavior without logging
  cookies or signed URLs.
- A custom `HttpClient.connectionFactory` must return a certificate-verified
  `SecureSocket` for HTTPS; Dart does not upgrade a direct custom socket.
  Keep the TLS wire regression test on the production transport, not the
  plain-HTTP playback fixture.
- Select only representations returned for the current account.
- Write downloads to a bounded temporary file, validate the completed asset,
  then atomically publish it to app-private storage.
- Make cancellation, resume, quota, partial-file cleanup, and checksum/container
  failures explicit.
- Do not invent a provider checksum. Missing length requires a bounded range
  probe; missing checksum requires audio-only MP4 structure validation and a
  locally computed recovery hash. Resume without a provider checksum requires
  a strong ETag. Local hashing is integrity evidence, not content authenticity
  or permission. Keep DNS-pinned public destinations, safe CDN headers, redirects
  disabled, and the one-job / 200-item / 1 GB limits.
- If authorization to download cannot be established, return `unsupported`;
  never silently switch to scraping or a bypass.

## Test boundary

Use sanitized recorded fixtures for parsing and deterministic contract tests.
Keep a small opt-in live probe for endpoint drift; it must not run in normal CI,
must not require committed credentials, and must never mutate a user account.

From the Windows-local staged checkout, the explicit anonymous probe is:

```sh
flutter test integration_test/live/bilibili_probe.dart -d windows
```

It generates an ephemeral QR and checks the unscanned state without displaying
or logging its URL/key, accepting credentials, or asking anyone to scan. It is
intentionally not named `*_test.dart`, so ordinary test discovery stays offline.

With the account owner's explicit permission, the separate `flutter-win.sh live`
action reads the production app's existing secure session to check authenticated
public search, metadata, resolution, and bounded CDN range responses. The probe
also checks repeated native/controller playback transitions and one authenticated
following page plus the first followed creator's public video/playlist pages.
It never modifies following relationships. The probe
wraps the vault as read-only, never opens the user's library, and emits only
counts, booleans, HTTP status, and safe failure categories. Never print response
bodies, signed media URLs, cookies, tokens, QR keys, or private account metadata.
The demo flavor uses a different vault key and cannot reuse the production login.
