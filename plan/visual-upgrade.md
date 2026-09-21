# BPlayer visual upgrade

Baseline: `b2dc604` (0.6.0). Finish and commit that release before this work.
Implement the ordered items below, committing each completed item separately.
Do not combine the redesign into one final commit.

## Research and direction

Reference review: 2026-09-21.

- The supplied [Bing image search](https://www.bing.com/images/search?q=%E6%8B%9F%E5%A3%B0+app)
  leads to Mimicry/Musicxx. The canonical project is now
  [coolight7/musicxx](https://github.com/coolight7/musicxx), not a similarly named
  fork. Its README links to the [current official site](https://download.music.bool.run/).
- Inspected the project's official light/dark
  [player previews](https://github.com/coolight7/musicxx/tree/main/res/image).
  They emphasize a large circular cover, spacious hierarchy, soft raised edges,
  cool neutral surfaces and a restrained accent progress track. The supplied
  car-mode reference matches the dark preview.
- The [older visual review](https://xiaoyi.vc/mimicrymusic.html) describes its
  tactile styling; its linked 2023 images now return 404. Do not present those
  images, or the search summary's outdated platform list, as current evidence.
- Borrow visual principles, not artwork, lyrics, product logos, code or elaborate
  effects. Reference screenshots remain outside the repository and product.

Direction: an artwork-led, softly layered player, with purposeful rounded
surfaces, stronger typography, compact navigation and prominent transport.
Keep the existing Spotify-inspired green and Bilibili-inspired pink/blue
choices, light/dark/system settings and high-contrast variants. Avoid default
Material appearance without replacing Material's interaction/accessibility
mechanisms. Prefer a static circular cover over a fake spinning turntable.
No full-screen blur, continuous decorative animation, animated background,
palette extraction on the UI thread, new network font, or startup fetch.

## Ordered implementation

| Order | Item and commit boundary | Depends on |
|---|---|---|
| 1 | Prepare three selected transparent logo assets and a square icon master | Reviewed plan |
| 2 | Upgrade shared theme tokens/components and key surface styling | 1 |
| 3 | Reorder navigation and introduce Settings | 2 |
| 4 | Separate player/queue pages and correct queue-row alignment | 3 |
| 5 | Redesign car mode and remove both confirmation dialogs | 4 |
| 6 | Place logos and generate every platform's launcher/web icons | 5 |
| 7 | Self-review, fix findings, verify and package the complete redesign | 6 |

Work sequentially where shell, player, localization, tests or shared tokens
overlap. A bounded asset-generation task can run separately from nonoverlapping
code, but only one owner may use the shared Windows staging/build directory.
Do not parallelize dependent UI changes merely to use agents.

### 1. Branding preparation

Use the owner's supplied AI-generated sheet. Discard the top-left option.
Extract top-right horizontal TV wordmark, bottom-left stacked TV wordmark and
bottom-right horizontal triangular wordmark separately. Preserve original
colors and intended dark interiors. Remove only exterior background and
unintended halos; inspect on white, dark slate and checkerboard backgrounds.
Retain a standalone square TV symbol derived from the bottom-left option for
small icons, where a wordmark would be unreadable. Do not stretch images or
pretend upscaling creates vector detail. Keep reproducible local image tooling
and record asset provenance; no upload to third-party background-removal tools.

### 2. Design system

Centralize surface, border, radius, spacing and typography decisions in the
existing theme/shared widgets rather than restyling each screen independently.
Use low-cost shallow depth on important surfaces, clear selected states and
large artwork. Retain adequate contrast and visible keyboard focus; raised
decoration must not be the only boundary or state cue. High contrast removes
decorative ambiguity. Preserve minimum 48px controls.

Apply consistently to browsing, settings, mini-player and player controls;
later commits reuse these decisions for the queue and car surfaces.

### 3. Navigation and Settings

Order both desktop and compact navigation:
**Discover -> Library -> Offline -> History -> Settings**.
Settings replaces the destination name Account, but still contains login,
session management, language and appearance. Account-related action labels
may remain accurate inside Settings. Use named destination mappings, not
fragile hard-coded indices. Update entry points, import/login callbacks,
fixtures and tests. Preserve existing default launch behavior unless explicitly
changed, tab state during resizing, mini-player continuity and keyboard access.

### 4. Player and queue

Compact/medium: a real full-page player opened from the mini-player, with a
clear queue button opening a separate full-page queue. Back/close returns to the
previous surface without changing playback or duplicating a native video
surface. Hide unrelated bottom navigation on immersive player/queue pages.
Window resizing must preserve current playback, selected browsing destination
and a predictable player/queue back stack.

Expanded: retain the bounded desktop player pane; queue access opens a separate
bounded page rather than nesting a scrollable list in the player.
Each surface owns one vertical scroll. No shrink-wrapped eager 500-row list.
The queue remains lazy, complete and automatically locates the current chapter;
retain explicit locate, disabled/busy state and selection semantics.

Fix row imbalance at its source: center title/icon inside the row's allocated
height with symmetric vertical padding, rather than placing a minimum-height
ListTile at the top of a larger itemExtent. Test long one/two-line titles,
selected states and 200% text, including the last row.

### 5. Car mode

Remove entry and exit dialogs. Entry immediately switches to the simplified
surface while safely completing/cancelling video-to-audio transition, preserving
position, rate and accepted play/pause intent. Exit is a large icon button;
system Back also exits immediately. Handle rapid enter/exit and busy playback
without leaving a detached video surface or trapping navigation.

Use a large static cover/disc, readable current title, progress, dominant
play/pause and attractive large previous/next and +/-15s controls. At least
64px transport targets when space permits. Tap non-control background/cover
to toggle once. Nested seek, transport, exit and accessibility actions must
not also activate page-tap playback. Preserve explicit keyboard/screen-reader
play/pause. Empty/loading/buffering/error states stay understandable.

Use granular position listening only for progress. Large text and landscape
must retain reachable transport/exit; allow a single fallback scroll rather
than clipping controls. No browsing or video in this mode. It remains a manual
low-interaction screen, not a driving-safety guarantee or vehicle certification.

### 6. Logo placement and platform icons

Use aspect-appropriate variants in app chrome/Settings without competing with
content; ensure the three selected variants have deliberate uses. Preserve
application identity, platform bundle identifiers and user-data locations.
Generate Android legacy/adaptive icons, iOS AppIcon, macOS AppIcon, Windows ICO,
and web favicon/PWA icons from the square symbol. Follow platform masking,
safe-zone, size and alpha requirements (opaque iOS icons, transparent Android
foreground). Verify actual manifests/resources, not just generated filenames.
Production should include actual brand assets but no reference sheets/previews.

### 7. Self-review and delivery

Review the complete baseline-to-final diff against every item above. Reproduce
and fix findings; commit coherent corrections separately. Check navigation and
route lifetime, selected queue locating, video fullscreen/mode changes, album
history, car gesture propagation, localization, keyboard access, contrast,
asset edges/platform icon coverage and demo-production boundaries.

## Budgets and acceptance

- No new service, polling, HTTP request, database scan or media engine at startup.
- One player/clock; navigation does not restart audio or lose resume history.
- Lazy 500-chapter queue; artwork remains size-bounded through existing provider.
- No high-rate position rebuilds of shell/theme, entire player or queue.
- No perpetual effects; shallow shadows only, bounded packaged branding.
- Four required sizes: 360x800, 390x844, 700x900, 1280x800; retain ultrawide
  bounds, direct resize tests, portrait/landscape and 200% text coverage.
- English/Chinese; both palettes and brightnesses; high contrast and keyboard.
- Focused regression tests per item; Windows verification/build after meaningful
  changes. Inspect deliberate snapshots and native compact/expanded frames.
- Repeat named 500-chapter profile scenario; record frame budgets without an
  unsupported comparative performance claim.
- Final clean production build, actual asset audit, self-signed ZIP/hash check
  and versioned delivery notes. Do not auto-launch against the owner's library.

Current environmental limitation: Windows session is disconnected, which blocks
speaker output, EGL/video and OS-compositor screenshots. Recheck own-session
state before interactive tests. Do not change RDP/security settings, fake
captures or weaken gates. Keep unavailable evidence explicitly blocked and
distinguish native Flutter framebuffers from real OS captures. Physical mobile
background/headset/rotation/vehicle tests remain a separate release gate.

## Implementation record

| Item | Commit |
|---|---|
| Ordered plan and verified references | `040519c` |
| Three transparent logos and square master | `18b400c` |
| Shared layered design system | `f65d68b` |
| Named navigation and Settings | `3ea5452` |
| Separate immersive player and lazy queue | `e5c1042` |
| Immediate, artwork-led car mode | `8a74bbb` |
| Brand placement and all-platform icons | `a8304c4` |
| Self-review navigation/empty-state corrections | `9830796` |
| Isolated native debug-test environment | `1e5f892` |
| Fullscreen theme correction and final visual review | `f6a030d` |

The three image variants were inspected on light and dark backgrounds. Only
the four in-app PNGs enter Flutter's asset manifest. Platform checks cover
catalog filenames/sizes, iOS opacity and exact edge compositing, Android's
foreground safe zone, seven Windows ICO resolutions, favicon linkage and
opaque maskable web icons. The web directory is a static icon preview, not a
new supported player target.

### Self-review findings and corrections

- Reproduced Following resetting to Search after returning from player/queue
  pages at compact and expanded sizes. The browsing widget was being removed
  from the tree. Retain only the active browsing subtree offstage, with its
  tickers disabled, rather than caching every destination or duplicating state.
  Regression tests require the same discovery state and uninterrupted playback.
- An empty queue had a blank body and an irrelevant locate action. Reuse the
  localized empty-state component; English/Chinese tests exercise empty,
  populated/current-located, and empty-again transitions.
- Icon generation exposed two upstream iOS tooling defects: wrong background
  channels at alpha edges, and modification of unrelated Xcode asset-symbol
  compiler settings. iOS images now render locally from the catalog without
  modifying Xcode settings; the maintained generator handles the other catalogs.
- A native debug test crashed with Windows exception `c0000005` after logging
  `NativeReferenceHolder: Located`. Dependency inspection established that its
  debug hot-restart pointer file is keyed only by PID and survives process exit.
  Windows PID reuse therefore resurrected a stale address.
  The failed process's pointer file was also confirmed to predate its process
  creation time, rather than belonging to a legitimate in-process hot restart.
  Native bridge commands
  now use individually created, cleaned TEMP/TMP directories, preserving the
  caller environment. Isolation/failure-cleanup checks pass. No media error is
  suppressed and production/profile code does not use this debug holder.
- Final screenshot review found fullscreen video replacing the selected
  appearance with generic dark Material styling. Four regressions reproduced
  the lost palette, brightness and high-contrast scheme. Fullscreen now inherits
  the selected app theme while the video picture itself retains black
  letterboxing. The native video fixture also uses the actual app theme.
  This removes a theme override; it adds no polling, resource cache or
  playback-engine work.

Review covered navigation/state ownership, queue laziness/row centering, video
surface uniqueness, playback/car races, gestures, keyboard/semantics, localization,
contrast, image budgets, manifests, source identities and fixture boundaries.
Security check passed for the scoped native-test isolation: only newly created
owned directories are deleted; no credentials, trust stores, user media,
application data or global temporary directories are modified.

### Windows verification and visual evidence

The Windows desktop subsequently became active (own-session WTS state 0).
The complete corrected cycle, including the fullscreen appearance correction,
passed with Flutter 3.47.5 / Dart 3.13.4:

- Formatting and analysis; **517 unit/widget tests** and **3 unflavored
  production-boundary tests**.
- Real non-silent PCM decoding, speaker-backed playback, native rendering,
  **5 streaming cases**, **3 video cases**, and a clean production build.
- All native debug invocations used fresh isolated temporary directories.
  No stale reference-holder address was reused.
- The authorized saved-session live probe passed search, artwork decoding,
  collections/followings, exact audio/video HTTP 206 ranges, a positively
  authorized one-byte offline probe, native seek/resume, decoded paired AVC/AAC
  video, and two controller stress cycles using a real WASAPI clock. It reported
  no native fatal kinds. It did not modify user relationships or the library,
  persist live URLs, or save private video frames.

The profile-mode 500-chapter/six-fling sample recorded 125 frames at a
1267 x 684.5 logical viewport: UI p95 **4.201 ms**, raster p95 **7.186 ms**,
UI maximum **44.44 ms**, raster maximum **15.197 ms**, and **one frame above
16.67 ms**. This is representative evidence, not a matched-baseline speedup
claim or proof of device-wide sustained frame rate.

Real foreground-client Windows screenshots were inspected for Settings/
branding, player, queue and car mode at **390 x 844** and **1280 x 800**, with
Windows DPI **192 (200%)**. English/dark Spotify and Chinese/light Bilibili
variants cover branding and car mode; English/dark covers player and queue.
The queue begins at the selected chapter without truncating its backing list;
primary car controls and the icon exit are visible in both layouts.
Artifacts and capture sidecars are outside the checkout under `v7-visuals/`.
Earlier disconnected-desktop black captures are not accepted evidence.

The final themed native-video fixture was also inspected at both required
viewports (`themed-video-en-inline/`). Its real native fullscreen capture
(`themed-video-en-fullscreen/os-fullscreen.png`) preserves the actual
**1728 x 1084 logical** client geometry at DPI 192; it is not labeled as a
phone screenshot. Original decoded video, matching green controls, seek,
transport and volume are visible. A separate 30-second paused-video process
sample accompanies the inline capture; it measures the instrumented fixture's
root process, not total GPU/child memory or a production-only startup baseline.

The live probe and native Windows checks close the historical desktop blockers
recorded for 0.6. They do not certify Android/iOS screen-off playback, Bluetooth
reconnection, mobile rotation, CarPlay, Android Auto or Tesla integration.
Those still require physical-device validation. No Android SDK, trust root,
Defender exclusion or remote-desktop policy was installed or changed.

### Delivery: 0.7.0

The final clean production rebuild follows all demo/profile/live runs and uses
source commit `f6a030d`, version **0.7.0+7**. The local deliverables are:

- `%USERPROFILE%\Downloads\BPlayer-0.7.0-windows-x64-selfsigned\Release\bplayer.exe`
- `%USERPROFILE%\Downloads\BPlayer-0.7.0-windows-x64-selfsigned.zip`
- Matching `.zip.sha256` sidecar.

The archive is **34,605,200 bytes**, containing **30 files**. Every ZIP entry was
hash-compared with its signed-directory counterpart. The actual production
bundle contains the four runtime branding PNGs and no demo audio/video,
test/tool assets, source logo master or reference sheet.

SHA-256:
`65fccd2effc46dd9de49cea60c90802b6091cd52ae9410fd84a8c24c8406a572`

The existing non-exportable BPlayer development certificate signed a copied
release; the original build remains unsigned. Windows reports `UnknownError`
for the untrusted self-signed chain. This is development signing, not public
publisher trust, SmartScreen reputation or Defender approval. No security
policy was changed. Production was not auto-launched against the owner's real
library; native playback and UI execution used the explicit isolated fixtures.

Each requested implementation item and the self-review corrections are
committed. The 0.6/0.7 commits remain local; the earlier requested push covered
the 0.5 baseline. No PR, hosted release or mobile certification is implied.
