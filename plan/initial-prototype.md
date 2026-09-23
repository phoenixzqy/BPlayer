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
- Documentation: keep README as the first-visit overview, human reference under
  `docs/`, and implementation/validation guidance under `.github`. Update this
  plan with factual delivery status and remaining limitations.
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

## Follow-up 0.3.0: streaming, discovery, artwork, production separation

Changes:

- Individual-video keyword search remains available. Added creator-scoped
  collection/series browsing and bounded discovery of collections linked to
  keyword-matched videos. No verified global playlist keyword endpoint was
  found; the UI states these scopes rather than pretending to provide one.
- A signed-in live search exposed classroom promotional cards with empty BV
  identities inside video results. A failing regression reproduced the issue;
  only non-video cards are excluded, while malformed actual videos still fail.
- Resume positions are passed atomically to the native load operation.
  `media_kit` command acknowledgement is not media readiness: open and seek
  now await native playback-time/seeking state, with bounded timeout and
  disposal cancellation. Pending seek targets survive retry/failure paths.
  Buffering has its own presentation state rather than becoming a decode error.
- Video/collection artwork is typed, persisted with local snapshots, and reused
  throughout discovery, library, chapter lists, history, and the player.
  SQLite v3 preserves existing albums/history. Artwork fetching is
  credential-free and bounded to four concurrent transfers, 2 MiB responses,
  512px decoding, and 48 cached images/12 MiB.
- Default production composition has no demo implementation imports or bundled
  original recordings. A separate demo entry/flavor has independent data and
  a separate secure-session key. Legitimate source preview/import remains a
  production feature. Build/packaging checks inspect actual assets, not just
  whether a demo button is hidden.
- Saved sessions are restored after the first frame. Temporary validation
  failures do not discard cookies, and late startup validation cannot clear a
  replacement QR session. The existing user installation was not modified.

Evidence collected on 2026-09-20:

- Windows formatting/analyzer, 193 unit/widget tests, both flavor asset
  manifests, speaker-backed playback, native PCM decoding, and native
  WAV/fragmented-AAC range-seek/restart tests passed. The latter use generated
  original hour-long audio, confirm new range requests near 30 minutes, require
  non-silent decoded samples, and enforce less than 8 MiB transferred per phase.
- With explicit owner permission, a read-only vault wrapper restored the actual
  signed-in Windows session. Public video search, five creator collections,
  hour-long audio metadata, bounded artwork decoding, CDN HTTP 206 responses,
  and native 30-minute seek/resume passed with shipping cache settings. No
  private metadata, tokens, or signed media URLs were logged or exported.
  One earlier uninstrumented native attempt failed; its exact cause was not
  established, and subsequent repeated probes passed. This is bounded live
  evidence, not a guarantee against external API/network failures.
- Inspected real Windows OS client-area captures of creator collections,
  related collections, album/chapter artwork, and now playing at 390x844 and
  1280x800, including English and Chinese. These explicitly labeled visual
  fixtures use original locally drawn artwork and fake playback; separate
  live checks establish real image/audio fetching. Screenshots remain session
  artifacts, not application assets.
- Profile-mode 500-chapter scrolling: 124 frames, UI p95 3.542 ms, raster p95
  6.686 ms, one frame over 16.67 ms (UI max 47.951 ms). The bounded lazy-list
  assertion passed. This is not a matched-baseline speedup claim.

Upgrade by closing the older application before launching the new version;
do not run old/new library writers concurrently during migration. The
development certificate remains self-signed and is not public Windows trust.
Android/iOS background playback and macOS runtime validation remain separate.

Production artifact:

- `%USERPROFILE%\Downloads\BPlayer-0.3.0-windows-x64-selfsigned.zip`, with the
  extracted `BPlayer-0.3.0-windows-x64-selfsigned\Release\bplayer.exe`.
- 21,131,944 bytes; all 18 ZIP files match the signed directory by hash.
  No demo recordings, fixtures, test sources, or preview-test assets are present.
- SHA-256:
  `34638b21313caadb1fa2ac3b79ec4a2f0027f2e066eb2fe2931c04b112a0f056`.
- The complete corrected Windows `verify` command passed, including every
  native test and the production bundle audit. The separate demo release also
  built successfully. Tests used isolated local data; the delivered executable
  was not automatically launched against the user's production library.
- Only our copied executable was signed with the existing development
  certificate. No private key export, trusted-root import, Defender exclusion,
  or other security-policy change was made. Windows still reports the chain
  as untrusted (`UnknownError`).

## Follow-up 0.4.0: playback state, history cleanup, followed creators and queue

Changes:

- Reproduced native audio continuing after the controller entered an error state
  and stopped accepting position events. Terminal failures now stop native audio
  and clear playing/buffering state; native seek readiness preserves playing
  versus paused intent. Failed seeks retain their requested target for retry.
- Reproduced a second frozen-progress cause: an interrupted slider gesture left
  a stale drag preview covering subsequent real progress. Playback transitions
  now discard that preview. Conflicting transport, history-resume and album-play
  controls are disabled during a transition.
- A restored paused chapter can now be positioned before playback. Its existing
  history owner survives preloading, so the position is saved without fabricating
  a listening event; first actual play also establishes shuffle listening order.
- Native stalled-response evidence exposed media_kit's five-second network
  timeout preceding our twenty-second operation deadline. The adapter now uses
  one consistent budget. Slow range reads, timeout/stop/retry and repeated
  play/pause/seek/resume are exercised without changing to a null audio sink.
- Album deletion removes its owned timeline/resume data in one transaction,
  stops/clears its active queue, and waits for a pending playback transition.
  Late history writes cannot recreate deleted-album entries. SQLite v4 also
  removes orphaned album timeline rows left by older deletions, while preserving
  standalone plays and history owned by other albums sharing the same source.
- Discover includes read-only Following, creator videos and creator playlists.
  Account identity is derived internally. Current-page filtering is explicitly
  labeled, pages are bounded, obsolete requests are cancelled, and account-scope
  changes clear the memory-only data. No follow/unfollow operation was added.
- The complete lazy queue replaces the twelve-item suffix preview. It locates
  the current chapter on entry/change and provides an explicit locator action.
  Tests cover reaching both ends of a 500-chapter queue at four viewports and
  100%/200% text scaling without eagerly constructing all rows.
- Production assembly now starts with `flutter clean` in the isolated Windows
  workspace. A real demo-to-production build exposed stale recordings in
  Flutter's shared incremental asset output; a clean rebuild resolved it.
  The post-build and package audits still reject forbidden assets rather than
  silently deleting leaked files.

Evidence collected on 2026-09-20:

- Windows static analysis and 269 unit/widget tests passed, plus the three
  unflavored production-boundary checks. Focused fixture assertions also verify
  that the native queue fixture really has 58 chapters with chapter 30 selected.
- Five Windows streaming cases passed: real WAV and fragmented AAC range seeks,
  disposal during loading, a twenty-second timeout followed by a successful
  six-second-delayed range response, and four repeated controller transition
  cycles with advancing UI position. Separate non-silent native PCM decoding
  passed without speakers.
- The authorized read-only saved-session probe passed public search/metadata,
  cover decoding, a bounded 4096-byte HTTP 206 response, native middle seek and
  resume, and two repeated controller cycles around 48 and 30 minutes. It also
  read one following page and the first followed creator's video/playlist pages.
  Only aggregate counts/booleans and safe diagnostic categories were emitted.
  No account relationship, credential, or production-library data was modified.
- Profile-mode 500-chapter scrolling produced 224 frames: UI p95 2.412 ms,
  raster p95 5.419 ms, one frame over 16.67 ms. This is a bounded scenario
  measurement, not a matched-baseline speedup claim.
- Inspected native Windows Flutter framebuffers for following, creator videos,
  creator playlists, provider-error state and the full-queue player at 390x844
  and 1280x800, including English and Chinese. All use visibly synthetic data
  and original artwork. They are not OS-compositor screenshots.
- **Environmental gates remain blocked:** full `verify` stopped at the
  speaker-backed native case because the Windows session had no audio output
  device. OS `PrintWindow` screenshots were black and rejected. No hardware
  check was skipped, no null-sink fallback was substituted, and no remote desktop
  or security policy was changed. Native decoding/framebuffers do not establish
  audible output or OS chrome/compositor correctness.
- The final clean production Windows build and asset audit passed. The bundle
  contains no demo recordings, capture/test sources, or fixture assets. Live
  success does not guarantee that external CDN/risk-control failures cannot recur;
  those failures now have explicit, recoverable playback state.

Production artifact:

- `%USERPROFILE%\Downloads\BPlayer-0.4.0-windows-x64-selfsigned.zip`, with the
  extracted `BPlayer-0.4.0-windows-x64-selfsigned\Release\bplayer.exe`.
- Executable version `0.4.0+4`; 21,162,020 archive bytes and 18 files, every one
  verified against the signed directory by hash.
- SHA-256:
  `9a234d248baefa3f64fd47d292b242b13438849dcffa8d667d7041992674d7d8`.
- Reused the existing non-exportable development certificate; Windows still
  reports the untrusted self-signed chain (`UnknownError`). No trust-store or
  Defender changes were made.

Close older versions before launching the upgrade so that old and new processes
do not write the library concurrently. The delivered executable was not
automatically launched against the owner's library.

## Follow-up 0.5.0: local curation, synchronization, and mobile listening

Requested scope: local favorite creators, source-aware album synchronization,
cache management, background/mobile media controls, source-title defaults,
Spotify/Bilibili-inspired themes, cover-tap playback, and simplified car controls.

Implementation constraints:

- Local favorites are deliberate persisted selections, not a mirrored following
  graph or a mutation of the user's Bilibili account.
- Imported albums retain stable source provenance and a complete upstream
  baseline. Refresh is explicit, previews differences, preserves local changes
  by default, and rejects incomplete or stale results before applying them.
  Existing albums without provenance do not guess an upstream identity.
- Cache clearing is separate from deleting saved audio, original media, library
  data, history, or credentials. No cleanup interrupts active playback.
- Mobile uses OS background-media and audio-session integration. Reconnection
  resumes only a route-loss pause, not a manual pause. OS force-stop and
  terminated-process resurrection are not promised.
- Car mode is an optional low-interaction phone screen, not certification for
  Android Auto, CarPlay, or Tesla. Bluetooth media controls require actual phone
  and vehicle validation.
- Theme colors are inspired by public palettes, not copied brand assets or a
  claim of affiliation. Accessible foreground colors take priority over exact
  brand matching.

Performance budgets: no startup sync/network work, no idle polling or animated
decoration, explicit asynchronous storage scans, bounded creator/sync datasets,
lazy lists, bounded artwork decoding/cache, and no high-rate player-position
updates rebuilding the application theme or browsing surfaces. Profile the fixed
500-chapter Windows scenario; do not infer mobile background behavior from it.

### Windows verification and delivery, 2026-09-21

- Full `flutter-win.sh verify` passed: formatting, analysis, **387 unit/widget
  tests**, **3 unflavored production-boundary tests**, native non-silent PCM
  decoding, speaker-backed native playback, native rendering, all five streaming
  cases, and a clean production build with asset audit.
- Native verification initially exposed two asynchronous transport regressions:
  a busy toggle cancelled an in-flight seek resume, and seek read a delayed
  `isPlaying` event instead of accepted play intent. Three regression tests
  reproduced the failures before the controller fix. The unchanged native
  streaming test then passed all repeated seek/play/pause cycles.
- Profile-mode 500-chapter/six-fling evidence: 136 frames, UI p95 **5.423 ms**,
  raster p95 **7.879 ms**, one frame over 16.67 ms (UI maximum 44.217 ms).
  This is a representative profile result, not a comparative speedup claim.
  Debug-mode timing from the full verification run is not performance evidence.
- The authorized read-only saved-session probe passed search, hour-long
  metadata, artwork decode, collection browsing, an exact 4096-byte HTTP 206
  range, native middle seek/resume, two controller cycles, and following/creator
  pages. No user library or online following relationships were changed.
- Early disconnected-desktop OS screenshots were black and rejected. Once the
  interactive Windows session became available, genuine OS client-area captures
  were taken and inspected at **390x844** and **1280x800**, 200% display scaling:
  source-sync previews (English/Chinese), favorites, import, cache, both themed
  players/settings, and car mode. Native framebuffer captures remain supplemental
  evidence. The artifacts are session-only, not product assets.
- Android/iOS native builds and physical headset/vehicle behavior remain
  **unverified**. The implementation and deterministic policy tests do not
  replace the mobile release checklist below.

Production artifact:

- `%USERPROFILE%\Downloads\BPlayer-0.5.0-windows-x64-selfsigned.zip`, with
  extracted `BPlayer-0.5.0-windows-x64-selfsigned\Release\bplayer.exe`.
- Executable version **0.5.0+5**, archive **21,242,479 bytes**, **18 files**;
  every ZIP entry hash-matches the signed directory. No demo recordings,
  test/capture sources, or fixture assets are included.
- SHA-256:
  `d7ebe4a910517d36f114b59df9cd69aba8fa4ef5dcc32609105f4b09320c4f60`.
- Reused the existing development certificate. The self-signed chain remains
  untrusted (`UnknownError`); no trust-store or Defender settings were changed.
  Close older versions before upgrading. The production executable was not
  automatically launched against the owner's library.

### Mobile media session implementation and release gate

The mobile adapter uses `audio_service` for OS media controls/foreground service
and `audio_session` for speech-category focus, interruptions, and route events.
The media handler invokes the existing controller (never a second audio engine).
Position publication is event-driven: OS clients extrapolate ordinary progress;
discontinuities publish at most once per second. One reconnect debounce and one
route-settling timer replace polling, and all subscriptions have explicit owners.

Composition contract: construct `MediaKitEngine`, then await
`PlatformMobileAudioSession.create()` and inject the result as the controller's
`audioFocus`. After restoring the paused player, await
`MobileAudioService.initialize(player:, session:, notificationChannelName:)`
with localized `mobileAudioChannel`. Both factories return null on desktop.
Keep the binding/session for the app's lifetime, including screen lock and
background/paused lifecycle states. On final disposal: dispose the service
binding, await `player.shutdown()`, dispose the session, then dispose the
controller's notifiers. Initialization failures must surface, not silently
disable mobile media support.

Resume requires the same still-valid playback revision, a matching single
external route, successful focus activation, no unresolved interruption/error,
and a reconnect within ten minutes. The route is checked again after acquiring
focus. Manual transport, sleep expiry, errors, unknown interruption endings,
other routes, and disposal invalidate automatic resume. Interruptions retain
focus ownership while paused so Android can deliver its gain callback; an
explicit pause/stop abandons focus. Android's service remains foreground while
paused to avoid an Android 12+ background foreground-service restart.

Android device inventory is **not** routing evidence. On Android 13/API 33+ the
small engine-owned native bridge queries
`AudioManager.getAudioDevicesForAttributes` for anticipated `USAGE_MEDIA`
routing, checks that music/speech routes agree, and excludes ambiguous or
speaker-only outputs. A connected-device event only triggers this query; it
does not authorize playback. Bluetooth address/identity may be hidden or change,
in which case automatic reconnect conservatively does not occur. Older Android
versions lack this public routing query: unplug/noisy events still pause and
standard Bluetooth/lock-screen play remains available, but inventory additions
never auto-resume. iOS checks actual `AVAudioSession.currentRoute` output UIDs.
Do not infer a guarantee of Android's exact libmpv AudioTrack route from an
anticipated routing query; device/OEM validation remains mandatory.

This is standard Bluetooth media/AVRCP support, including compatible Tesla
Bluetooth controls, **not** a native Tesla app, Android Auto certification, or
CarPlay entitlement. OS process kill, force-stop, battery policies, and iOS
suspension of an idle player can end the session. No resurrection or
indefinitely running paused process is promised.

Before a mobile release, validate on physical Android and iOS devices:

- Stream and local playback through screen-off/background transitions; long
  chapter boundaries, seeks, network stalls, and expiring URLs.
- Lock-screen/notification play, pause, seek, next, previous, rate, and stop;
  wired and Bluetooth buttons; real vehicle AVRCP, including Tesla if available.
- Playing-versus-paused unplug/reconnect, fast route flaps, different devices,
  multiple outputs, route selection while still connected, hidden Bluetooth
  identities, and Android below/above API 33.
- Phone calls, navigation duck requests (spoken audio pauses), focus denial,
  overlapping interruptions, unknown endings, manual pause during interruption,
  and sleep expiry during load/seek/focus acquisition.
- Android 12+ foreground restrictions, Android 14+ media-playback service
  permission, OEM battery restrictions, notification removal, iOS background
  audio capability, user force-stop, task removal, and cold restore without
  autoplay. Verify media_kit does not subsequently override the speech session.

No Android SDK/toolchain changes or real-device validation were performed in
this implementation task; Linux policy tests are not evidence for these gates.
Official references consulted 2026-09-21:
[audio_service](https://pub.dev/packages/audio_service),
[audio_session](https://pub.dev/packages/audio_session),
[Android anticipated media routing](https://developer.android.com/reference/android/media/AudioManager#getAudioDevicesForAttributes(android.media.AudioAttributes)),
[Android per-player routing](https://developer.android.com/reference/android/media/AudioRouting#getRoutedDevice()).

## Follow-up 0.6.0: bounded desktop layout and dual-mode playback

The completed 0.5.0 changes were committed as `6997fb9` and pushed to `main`
before starting this follow-up.

- Center the application shell within 1,600 logical pixels and constrain the
  main reading/browsing column to 1,000 pixels. Preserve compact navigation
  and the expanded 350-pixel player pane. Car mode and fullscreen video use
  their own full-viewport surfaces.
- Keep audio as the default. Add explicit audio/video selection using one
  native playback owner, preserving position, rate, accepted play/pause intent,
  album history and cancellation semantics. Resolve separate DASH audio/video
  representations late, without persisting their signed URLs.
- Provide fullscreen, orientation locking where supported, and double-tap
  left/right 15-second seeking with visible accessible alternatives.
- Research permitted offline audio downloads. A playable CDN URL is not a
  download grant: require fresh positive provider permission and reject
  restricted, unavailable or ambiguous content. Keep saved audio distinct from
  video playback; an audio-only saved copy must not masquerade as offline video.
- Preserve bounded transfers, quotas, cancellation/resume, atomic publication
  and integrity checks. Do not invent an upstream checksum, forward account
  cookies to CDNs, or adopt third-party DRM/payment/download bypasses.

Performance budgets: no layout polling or startup metadata calls, no video
decoder/surface until explicitly requested, modest default video resolution,
one clock/native player, granular progress updates, one bounded download at a
time, and no interruption of audio when browsing or resizing. Measure the
existing profile scenario and the native video transition path.

Validation must include the four existing viewports, 200% text, 3440x1440
ultrawide layout assertions, localized video controls, paused/playing switching,
seek/retry/cancellation races, separated audio/video synchronization, permitted
versus denied downloads, and production/demo asset boundaries. Run the full
Windows cycle, inspect real compact/expanded/ultrawide Windows screenshots,
then clean-build and package production. Android/iOS orientation, background
video/audio, Bluetooth and real vehicle behavior still require native devices.

### Implementation and verification evidence

- Added a stable main-pane identity after a regression test reproduced Following
  resetting to Search during a direct expanded-to-compact resize. Width limits
  and browsing state now survive the same transition at 200% text scale.
- One native player owns both modes. Audio-only startup does not initialize
  video output. Paired AVC/AAC playback, mode transitions, actual decoded frames,
  and corrupt-media rejection passed the three native Windows video cases.
- Permission-backed Bilibili audio downloads use fresh authorization, bounded
  range probes, strong-validator resume, structural audio-only validation, and
  atomic publication. Unsupported local-video extraction is explicitly disabled.
- Disabled libmpv's implicit append-only disk cache. Forward/backward limits are
  16 MiB/4 MiB per demuxer with a 30-second read-ahead target. Exact native property
  assertions and all five uncached-range/streaming cases passed with this policy.
- An earlier full Windows cycle passed 493 unit/widget tests, three production
  boundaries, PCM, speaker playback, rendering, five streaming cases, three video
  cases, and a clean production build. After the final cache/state fixes,
  formatting, analysis, 493 tests, three boundaries, and non-silent native PCM
  passed again; the full cycle then stopped at the unavailable speaker endpoint.
- The authorized read-only live probe established fresh offline permission,
  exact one-byte/4096-byte range responses, middle seek/resume, actual AVC/AAC
  frames and non-silent PCM twice. Its old unclocked PCM controller stress
  exceeded the harness's artifact bound; the replacement muted WASAPI stress
  has not completed and is not claimed as passing.
- Profiled the same 500-chapter/six-fling scenario: 227 frames, UI p95 2.093 ms,
  raster p95 4.812 ms, UI maximum 36.439 ms, raster maximum 14.513 ms, and one
  frame above 16.67 ms. This is not a matched-baseline improvement claim.
- Inspected synthetic Following and offline/cache native Flutter framebuffers,
  including compact and ultrawide layouts. These are not OS-compositor evidence.
  Black OS captures and failed-video-state resource samples were rejected.

**Final interactive gates are blocked:** the current Windows process's own
session reports WTS state 4 (disconnected). Audio endpoints and EGL surface
creation are unavailable, so the final speaker/video/fullscreen OS-capture
rechecks must wait for an active desktop. No RDP/security policy was changed,
no EGL error was suppressed, and no null sink replaced the speaker gate.
Native mobile orientation, lifecycle, headset and vehicle behavior also remain
unverified.

### Production artifact

- Final clean Windows production build and asset audit passed. The last
  localized-caption regeneration also passed all 493 Windows unit/widget tests
  and three unflavored production-boundary cases.
- `%USERPROFILE%\Downloads\BPlayer-0.6.0-windows-x64-selfsigned.zip`, with
  `BPlayer-0.6.0-windows-x64-selfsigned\Release\bplayer.exe`.
- Executable version `0.6.0+6`; 34,285,333 archive bytes, all 26 files checked
  against the signed directory by SHA-256. No demo audio/video or test assets.
- Archive SHA-256:
  `588f6ab521de8dd93f118c380abb3023a2e085496f8535b67735ef864bfb7d95`.
- Reused the existing non-exportable development certificate. The self-signed
  chain remains untrusted (`UnknownError`); no trust roots or security settings
  were changed. The production executable was not automatically launched
  against the owner's library. Close older versions before upgrading.
