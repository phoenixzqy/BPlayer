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

## Execution evidence

- Native toolchain: Flutter 3.47.5 / Dart 3.13.4, official stable revision
  `6a19cca56475dbfba1478ee68d7bd0c2ef891da1`. Existing Visual Studio 2022
  Enterprise C++/CMake and Windows SDK passed Flutter's Windows checks.
- The isolated Windows bridge built a real Flutter executable from a source
  path containing spaces. Its rendered client area was captured at 390x844
  logical pixels (780x1688 pixels at this host's 200% DPI).
- Bilibili anonymous probes on 2026-09-20: navigation returned the expected
  unauthenticated `-101` with WBI keys; QR generation returned code `0` and its
  initial poll returned `86101` (not scanned). Public metadata and unsigned
  search probes were rejected with HTTP 412 on this host. This is evidence of
  access/risk-control limits, not a reason to evade them.
- No consumer-web sandbox or test account could be substantiated in accessible
  official documentation. Search summaries conflated Open Platform and
  unofficial web APIs; they are not evidence that a sandbox exists.
- Three original spoken sample chapters were generated with Windows speech,
  independently of Bilibili. They can demonstrate real playback without a scan
  or third-party content access.

### Native verification and measurement

- A real Windows decoder initially exposed mixed-separator relative paths.
  Local sources now resolve to normalized absolute paths, with regression
  coverage.
- After the RDP session disconnected, Windows exposed no audio endpoint.
  The original speaker-backed smoke correctly fails at device initialization.
  It remains enabled: a separate native libmpv test writes and checks more than
  1 MB of non-silent PCM in a valid WAV. This demonstrates actual decoding,
  **not audible speaker output**.
- Native profile-mode 500-chapter scrolling (`1bebce4`, six flings):
  226 frames, UI p95 2.100 ms, raster p95 4.572 ms, UI max 5.676 ms,
  raster max 5.643 ms, zero measured frames above a 16.67 ms UI/raster budget.
  Measured logical viewport was 1267x684.5 on this Windows host. This is a
  scenario measurement, not an all-devices performance guarantee.
- Paused 500-chapter compact profile (`1bebce4`): 121.87 seconds,
  mean root CPU 0.231% of one logical core; working set 241.43 -> 240.88 MiB
  (peak 241.44 MiB), handles 383 -> 372. No claim of mobile battery behavior or
  long-term leak freedom is made from this bounded sample.
- Compact 390x844 and expanded 1280x800 native Flutter framebuffers were
  inspected at 200% Windows DPI, including Chinese text and a 500-track list.
  OS `PrintWindow` screenshots became black after RDP disconnected and were
  rejected, not presented as visual proof. Native framebuffers are explicitly
  labeled and do not prove window chrome or platform-overlay rendering.

## Delivery 2026-09-20

The Windows prototype is implemented and packaged; the external gates below
remain open. The release uses the normal `lib/main.dart` entry point at source
commit `07fa212`, not a demo fixture or a test audio-output configuration.

- Archive: `%USERPROFILE%\Downloads\BPlayer-prototype-20260920.zip`
  (28,191,790 bytes / 26.9 MiB), with a `.zip.sha256` sidecar.
- Extracted executable:
  `%USERPROFILE%\Downloads\BPlayer-prototype-20260920\Release\bplayer.exe`.
- SHA-256:
  `466f983ee5cce88c20808f6a8085ca3e8b563741488c7e3566ce597df12d4c4a`.
- All 26 extracted bundle files matched their release originals by hash.
  The extracted executable launched with a responsive native window.
- Windows formatting and analyzer passed, as did all 59 unit/widget/HTTP
  tests and the separate native non-silent PCM decode test.
- Final native profile run: 226 frames, UI p95 1.924 ms, raster p95 4.089 ms,
  UI max 5.995 ms, raster max 4.621 ms, zero measured frames above 16.67 ms.
  This is the same 500-chapter/six-fling scenario at 1267x684.5 logical pixels,
  not a claim of improvement from a statistically controlled comparison.
- Compact and expanded native full-player framebuffers were also inspected.
  Captures, raw measurements, and package evidence remain outside Git.
- Review regressions cover cross-track progress ownership, overlapping player
  transitions, native open-time errors, and replacement QR polling generations.

The source follows the planned feature/infrastructure boundaries. Focused
ChangeNotifiers and injected contracts provide state ownership without an
additional state-management framework; SQLite uses sqflite/sqflite_common_ffi
rather than adding an ORM or code generation to this prototype.

### Remaining external gates and deliberate boundaries

- **Audible output/native control-and-restart integration:** blocked by the
  disconnected Windows session's missing audio endpoint. The ordinary
  speaker-backed integration remains enabled and is not reported as passing.
  Reconnect with audio enabled or attach a device, then run the full Windows
  `verify` cycle. Real PCM decoding is separate evidence, not a substitute.
- **Live Bilibili:** real-account QR confirmation needs a human scan, and this
  host's public metadata/search probes encountered HTTP 412. Protocol fixtures
  do not establish live streaming or authentication success.
- **Offline:** local/demo copies are usable in the UI. Authorized remote range
  downloading has loopback-server coverage but requires a provider permission
  grant; arbitrary URL import and Bilibili downloading are not enabled.
- **Other platforms:** Android/iOS/macOS are scaffolded only. Native permissions,
  secure storage, file access, background audio, interruption handling, and
  lock-screen/headset integration still require platform-specific work and
  real-device validation.
- **Visual/performance scope:** disconnected-desktop OS screenshots were
  rejected; native Flutter framebuffer evidence does not cover system overlays.
  Startup latency, mobile battery, sustained playback/download contention, and
  long-duration leak behavior are not certified by the bounded measurements.

To listen without login: launch the extracted application, choose
**Library -> Open demo album -> Play album**, or import a local audio file.

## Follow-up 0.2.0: history, localization, QR correction

Implemented in source commit `aa203d5`:

- Album-owned last chapter and resume position, independent even when multiple
  albums contain the same source. Sequential, album-repeat, and shuffle modes
  persist per album; queue selection retains album identity and mode.
- Chronological session snapshots, paginated and bounded, with separate
  remove/clear semantics. Failed opens and application restoration do not
  fabricate listening events. The v1 -> v2 SQLite migration preserves existing
  library/progress data without inventing old listening timestamps.
- English-default and explicit persisted Simplified Chinese selection, official
  Flutter localization resources, typed errors, localized semantics, and
  parameterized dates/counts/numbers. Imported metadata remains unchanged.
- The QR failure was a client validation bug: live QR generation returned
  `account.bilibili.com`, but the old client allowed only `passport.bilibili.com`.
  Both exact HTTPS QR origins now work, without expanding API cookie scope.
  Actual Windows Flutter generation and polling reached the unscanned waiting
  state. Human-confirmed account login remains unverified.
- Focused review found and reproduced two further issues. Decoder duration is
  now retained in history snapshots so completed local files with unknown
  imported duration restart correctly on repeat/shuffle. Compact mini-player
  presentation now exposes localized playback failures without extra navigation.

### Validation and artifacts

- Native Windows formatting, analyzer, all **142 tests**, non-silent native PCM
  decode, and normal release build passed.
- Real English and Chinese Windows history screens were inspected at 390x844
  and 1280x800. Foreground client-area screenshots worked during this capture.
  Later timeline OS captures were black after the desktop disconnected again
  and were rejected. Both history tabs also have bilingual widget interaction
  and layout coverage at all four target sizes, including 200% text.
- The integration snapshot before final review fixes (`b4ae5f1` tree) measured
  226 native 500-chapter scrolling frames: UI p95 2.083 ms, raster p95 4.408 ms,
  no UI/raster frames over 16.67 ms. This is not a comparative speedup claim.
- Archive: `%USERPROFILE%\Downloads\BPlayer-0.2.0-windows-x64.zip`;
  28,599,862 bytes, 26 extracted files matching the release originals by hash.
- SHA-256:
  `b0692d96ac18bc84c586c6303081c0d3fa6e2b970fba72abbd489557fae00a92`.
- **Release launch gate blocked:** Windows returned Access Denied when launching
  the extracted release. Defender event 1121 identifies ASR rule
  `C1DB55AB-C21A-4637-BB3F-A12568109D35` for that executable. Its official name
  is [Use advanced protection against ransomware](https://learn.microsoft.com/en-us/defender-endpoint/attack-surface-reduction-rules-reference#use-advanced-protection-against-ransomware).
  No security settings, exclusions, signing trust, or alternate launch paths
  were changed to evade it. The archive is delivered, but launch approval
  requires the owner/administrator; release startup is not reported as passed.
- The earlier audible-device and real-account/live-service limitations still
  apply. Native profile UI operation and decoder evidence do not override the
  separate Defender release-launch gate.
