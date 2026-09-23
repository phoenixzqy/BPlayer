# BPlayer repository instructions

## Product

BPlayer is a performance-first, cross-platform audiobook player built with
Flutter and Dart. Android and iOS are the primary product targets; Windows and
macOS are supported desktop targets. Users create local albums from Bilibili
videos, multipart videos, seasons, series, favorites, and individual pages.

Albums are local application data. Persist stable Bilibili identities such as
`bvid` and `cid`, never temporary CDN playback URLs. Resolve a fresh playback
URL immediately before streaming unless a permitted local download is present.

Production navigation requires a verified Bilibili account. Scope preferences,
databases, downloads, and staged restores to that account's `mid`; close the old
workspace before opening another. Logout retains local account data, but never
expose it to another account or automatically assign unowned legacy data.

## Required skills

- Use `.github/skills/flutter-dev-cycle` to select validation appropriate to each
  implementation change; the full UI cycle is not required for every change.
- Use `.github/skills/flutter-performance-first` before designing, implementing,
  or reviewing runtime behavior.
- Use `.github/skills/adaptive-player-design` for UI and interaction work.
- Use `.github/skills/flutter-screenshot` when a change alters rendered UI.
- Use `.github/skills/bilibili` for Bilibili authentication, metadata, search,
  collection import, playback, or download behavior.
- Use `.github/skills/android-playback-debugging` for requested Android-native
  playback diagnosis and emulator verification, alongside the Windows cycle.

## Architecture

- Keep source modular and feature-oriented: `app/` owns composition,
  `core/` owns small shared contracts and primitives, `features/` owns cohesive
  user capabilities, and `infrastructure/` owns provider/platform adapters.
- Dependencies point inward toward typed domain contracts. UI components do
  not call HTTP, database, filesystem, or native player APIs directly.
- Design repeated UI and feature behavior as reusable, focused components.
  Keep state ownership explicit; avoid monolithic screens/controllers, circular
  imports, speculative frameworks, and duplicate business logic.
- Test modules through injected contracts. Demo providers must be visibly
  labeled and explicitly selected, never silent fallbacks for live API errors.
- Production builds must exclude demo providers, recordings, and test/capture
  entry points. Keep demo composition in `tool/`, with explicitly flavored
  assets and separate application data and secure-session storage.
- Keep provider-specific behavior behind typed interfaces. Domain, playback,
  persistence, and UI code must not depend directly on Bilibili response JSON.
- Model imported albums as user-owned snapshots that can be renamed, reordered,
  merged, and edited independently of their upstream source.
- Separate stable source identity, cached metadata, ephemeral playback
  resolution, and downloaded assets.
- Album listening history owns its last chapter and position by album identity;
  the same source can belong to several albums without sharing their resume
  positions. Chronological listening history is a separate, bounded view.
- Keep all application-facing text, errors, tooltips, semantic labels, and
  parameterized messages in Flutter localization resources. Support English
  and Simplified Chinese, with English as the default and a persisted explicit
  language choice. Do not translate user-created titles or source metadata.
- Domain/provider code exposes stable message identities and arguments, not
  locale-dependent strings or `BuildContext`; presentation resolves translations.
- Keep credentials out of SQLite and logs. Store session cookies and refresh
  tokens in platform secure storage.
- Treat unofficial Bilibili web APIs as unstable adapters. Surface protocol,
  authentication, entitlement, region, deletion, and risk-control failures
  explicitly.
- Do not bypass DRM, payment, regional restrictions, access controls, or
  download restrictions. Offline storage must be authorized for the content.

## Development policy

- Hosted CI is temporarily manual-only and disabled on GitHub. Install and use
  the full local pre-push gate described in `docs/local-validation.md`; retain
  change-scoped checks while iterating. Release remains enabled and unchanged.
- Optimize for low startup time, smooth scrolling, bounded memory, low idle CPU,
  and interruption-free audio before adding visual complexity.
- Keep expensive parsing, database work, networking, image processing, and
  waveform generation off the UI isolate.
- Use lazy, bounded collections and caches. Never retain unbounded artwork,
  search results, playback events, logs, or downloaded temporary files.
- Scope verification to the changed behavior. Run UI/widget flows, compact
  viewport checks, goldens, and screenshots only for UI-affecting changes
  (including interaction state, localization, assets, and UI dependencies).
  Release/CI/script-only changes need focused script/workflow tests and relevant
  build/package checks, not UI flows. Shared non-UI logic needs targeted tests;
  native behavior needs the affected native integration checks.
- Keep Windows as the fast native verification host and build when application
  compilation or packaging is affected. Compact viewport checks are not proof
  that Android or iOS background audio and lifecycle behavior work.
- Do not install or configure an Android SDK during routine development. Add
  native mobile validation only when requested or before a mobile release.
- Keep all durable LLM guidance under `.github`. Root-level compatibility files
  for other assistants must be symbolic links into `.github`, not independent
  copies.

## Change quality

- Fix root causes with small, typed changes.
- Keep authored files within their configured CI line-count group. Split large
  classes and objects by cohesive responsibility and explicit state ownership:
  extract focused collaborators or same-library components with narrow
  contracts, preserve the public API, and move tests with the behavior they
  verify. Never split arbitrary line ranges, create forwarding-only fragments,
  duplicate state, or weaken cohesion merely to satisfy the metric. A higher
  limit requires a documented format or responsibility that is clearer as one
  file; it is not an exemption for mixed concerns.
- Add tests with behavior changes and reproduce regressions before fixing them.
- Do not weaken tests, suppress diagnostics, silently catch failures, or return
  success-shaped fallbacks.
- Prefer official documentation. Clearly label community-documented behavior
  and record the date when an unstable external API was last verified.
