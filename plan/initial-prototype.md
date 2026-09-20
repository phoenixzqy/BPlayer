# Initial playable prototype

## Goal and delivery contract

Deliver a runnable, packaged Windows Flutter audiobook player, developed from
WSL without setting up Android tooling. Preserve an architecture suitable for
Android, iOS, and macOS, but do not claim native validation on those platforms.

Users create local albums, search Bilibili or paste a source, import chapters,
listen primarily to audio, and retain their library and listening position.
Stable source identities are permanent; CDN URLs are resolved on demand.
Offline downloads are supported only for authorized media.

The user will not be available to scan QR codes during implementation.
Therefore a clearly labeled, explicitly selected demo source with original or
licensed audio must exercise real native decoding, persistence, downloading,
offline playback, and the UI without external credentials. Live Bilibili
failures must never silently switch to demo data.

## Architecture

```text
lib/
  app/                    composition, bootstrap, adaptive shell, theme
  core/                   typed domain models, errors, narrow contracts
  features/
    library/              albums, track ordering, importing and persistence state
    discovery/            search and source preview
    session/              QR/session UI and state
    player/               queue, transport, resume, speed, sleep timer
    downloads/            offline lifecycle and storage UI
  infrastructure/
    bilibili/             HTTP transport, signing, catalog and session adapters
    demo/                 explicit deterministic source and owned sample audio
    persistence/          SQLite repositories and migrations
    playback/             native engine adapter
    storage/              secure credentials and download filesystem
  shared/widgets/         reused presentation components only
test/                     domain, adapter, persistence and responsive UI coverage
integration_test/         native Windows playback and end-to-end checks
tool/                     repeatable development/test utilities
```

Prefer Flutter/Dart, Riverpod, SQLite (Drift where useful), Dio,
flutter_secure_storage, qr_flutter and media_kit. Confirm current package
contracts and Windows support before adopting them. Use code generation only
where its benefits justify the maintenance. No premature multi-package split.

## Ordered milestones

### 1. Toolchain and first Windows build

- Locate existing Windows Flutter and Visual Studio C++ tools before installing.
- If missing, use official downloads and keep setup scoped and reproducible.
- Scaffold Android/iOS/Windows/macOS targets, pin SDK/dependency versions.
- Repair the WSL bridge as necessary; support paths with spaces and propagate
  native exit codes. Keep Linux/Windows Flutter caches separate.
- Gate: a real Windows build, not cross-compilation or a web preview.

### 2. Foundation and earliest playable slice

- Define typed source identity, track, album, playback source, session, and
  download capability models and injectable repositories/provider contracts.
- Persist local album snapshots and listening progress in SQLite.
- Add explicit demo catalog with redistributable audio and native playback.
- Build library -> album -> play/pause/seek/speed -> restart/resume first.
- Gate: a user can hear native-decoded sample audio with no network/login.

### 3. Bilibili catalog and import

- Verify current community endpoint documentation against observed responses.
  Official docs: https://open.bilibili.com/doc.
- Do not assume an official sandbox exists for consumer web APIs; investigate
  and record the result. Use local HTTP fixtures for deterministic contracts.
- Implement WBI key loading/signing, bounded caching and paginated search.
- Support BV/video links, multipart pages, seasons/series, accessible favorites,
  and page-specific imports with bounded pagination.
- Validate URL hosts and input shapes; keep credentials on appropriate domains.
- Keep provider JSON out of UI/domain code. Surface risk-control, entitlement,
  deleted/private, timeout and protocol errors.
- Gate: mocked HTTP contracts cover all adapters; record live anonymous probes
  separately and state any endpoint or account limitations.

### 4. QR sessions

- Generate QR, poll at a bounded interval, expose scan/confirmation/expiry/error
  states and cancel on disposal/logout.
- Securely persist domain-scoped cookies and refresh token; verify session
  restoration, logout and expired-session behavior.
- Implement refresh if the current protocol can be verified; otherwise expose
  explicit re-login with no invented renewal or success-shaped fallback.
- Gate: local HTTP tests cover authenticated and failure transitions. Real
  account confirmation remains unverified without human interaction.

### 5. Complete album and playback behavior

- Create/rename/delete albums; merge imports, remove/reorder tracks, preserve
  user edits and make refresh explicit.
- Resolve DASH audio late, select only returned representations, pass required
  media headers without leaking session secrets to unrelated hosts.
- Queue, previous/next, seek, speed, sleep timer, bookmarks, resume position.
- Retry expiry-shaped resolution once; do not endlessly retry unavailable media.
- Own player/subscription lifecycle and throttle persisted progress and UI ticks.
- Gate: real decoder playback, next/seek/speed/restart tests and independent
  resolver tests demonstrate behavior without conflating mocks with live media.

### 6. Offline downloads

- Explicit capability: allowed/unsupported/authorization-required.
- Bound concurrency/storage; support cancellation, partial-file recovery,
  range resume with validator checks, integrity/container validation and atomic
  publication. A changed server resource must restart rather than corrupt data.
- Prefer verified local assets; deletion cleans database/files consistently.
- Do not bypass DRM, payment, geography or provider download restrictions.
- Gate: local HTTP range server exercises interruption, resume, cancellation,
  failure and offline playback with owned audio. Bilibili download remains
  unsupported unless permission can actually be established.

### 7. Adaptive experience and visual evidence

- Library, discovery/import, album, now playing, queue, downloads and session.
- Shared reusable artwork, empty/error states, track rows and transport controls.
- Validate 390x844, 360x800, 700x900, 1280x800 logical viewports and large text.
- Cover keyboard focus, accessible labels, Chinese/English titles and theme.
- Gate: actual Windows captures plus deterministic widget/golden coverage.
  Store review screenshots outside Git; no PR upload unless a PR is requested.

### 8. Hardening, packaging and handoff

- Windows format/analyze/unit/widget/integration/build cycle.
- Profile repeatable 500-track, scrolling, idle, playback and download scenarios.
  Record measured scope, units, host, build and gaps; do not invent metrics.
- Initial targets: no application busy-loop while paused, bounded queues/caches,
  no ongoing memory growth across repeated library navigation; investigate
  repeatable frames exceeding the display budget in profile mode.
- Package the complete Windows release directory (EXE, DLLs, data), not just
  the executable, into a ZIP outside source control with checksum.
- README: setup, architecture, launch/demo steps, live API caveats and mobile
  gaps. Update this plan with factual delivery status and remaining limitations.
- Commit coherent implementation milestones with the required coauthor trailer.

## Completion evidence

1. Windows executable launches and native engine advances/decodes actual audio.
2. Demo works without a Bilibili account and is clearly distinguished from live.
3. Local albums/progress survive app restart.
4. Live search/import/streaming results and blockers are honestly reported.
5. QR contracts work in fixtures; real login is not claimed without a scan.
6. Authorized sample downloads play offline; restrictions remain enforced.
7. Responsive screenshots and performance measurements come from Windows.
8. Full portable Windows bundle and reproducible source are delivered.

## Plan review

Ready with the following clarifications incorporated: obtain native tooling
first; make a real no-login playback slice early; test HTTP protocol separately
from decoder behavior; never claim fixtures prove live authentication; and
deliver the full Windows runtime bundle. No user input is needed to start.
