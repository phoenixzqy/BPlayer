# BPlayer

## License

### Warning

This app is intended for personal and educational use. Respect the terms of
service and copyright laws. Do not download or redistribute content without
permission from rights holders. The authors are not responsible for any issues
that may arise from the use of this software.

MIT License — see [LICENSE](LICENSE) for details.

The interface uses a shared artwork-led design system: cool neutral layers,
shallow bordered surfaces, rounded controls and strong typography. Both
color-inspired palettes support light, dark and high-contrast presentation.
Fullscreen video retains the selected appearance, with black video letterboxing.
Artwork remains size-bounded; the design adds no blur, animated background,
network font or startup request.

The three selected BPlayer logos use transparent artwork with deliberate dark
wordmark surfaces. Compact chrome uses the TV symbol; expanded chrome, Settings
and the empty player use the matching wordmark variants. Android/iOS/macOS/
Windows icons and the web favicon derive from the same square symbol.
The web directory is an icon preview, not a supported browser player.
See [branding and regeneration](assets/branding/README.md).

Navigation is Discover, Library, Offline, History, then Settings on both
compact and desktop layouts. The app still starts in Library. Settings contains
language, appearance, login and session/privacy controls; changing layout or
destination does not restart playback.

The compact and medium player is an immersive page. Open its queue button for
a separate, full-length lazy queue; Back returns to the player, then to the
previous browsing destination. Desktop keeps a bounded player pane and opens
the queue as its own bounded page. Resizing preserves this playback back stack;
returning also preserves the active browsing tab rather than resetting Discover.

A local-first Flutter audiobook prototype: editable albums, real native audio,
listening progress, and an explicit Bilibili provider. Windows is the first
verification host; Android, iOS, and macOS projects are scaffolded, not certified
for release.

The current production Windows package is
`%USERPROFILE%\Downloads\BPlayer-0.7.0-windows-x64-selfsigned.zip`.
Its extracted executable is
`%USERPROFILE%\Downloads\BPlayer-0.7.0-windows-x64-selfsigned\Release\bplayer.exe`.
Close older versions before starting it. This package excludes demonstration
assets and controls; the signature is development-only, not public Windows trust.
This release combines bounded ultrawide layouts, permission-checked offline
audio and audio/video switching with the redesigned navigation, separate queue,
immediate car mode and native branding. The full Windows cycle and authorized
saved-session live probe passed; real compact/expanded and native fullscreen
screenshots were inspected. The earlier disconnected-desktop blockers are
resolved. Mobile background/headset/vehicle integration still needs native
builds and physical-device validation. See the
[0.7.0 delivery notes](plan/visual-upgrade.md#delivery-070).

## Sign in and listen

1. Extract the Windows ZIP and launch `Release\bplayer.exe`. Keep the complete
   bundle together, not an EXE copied alone. Windows machines without the
   Microsoft Visual C++ x64 runtime need the supported Microsoft redistributable.
2. Sign in with Bilibili using the login page. Until a session is verified,
   only that page is available: there is no library, player, settings, or backup
   navigation. Then use **Import audio or video** for your own supported media files.
   Local imports reference the selected files; moving a file makes it unavailable.
3. Open a chapter menu → **Save offline** to copy authorized local audio
   into app-private storage. **Offline** shows state and removes copies.
4. Close and reopen: albums, track order, bookmarks, and listening position remain.
   Restoring a session never starts audio automatically.

### Account-local storage (breaking change)

Each verified Bilibili `mid` owns a separate
`accounts/bilibili/<mid>/` directory under application support storage. Its SQLite
library, listening history, bookmarks, local creator favorites, preferences,
offline audio/partials, and staged backup restores are isolated together.
Logout stops playback and transfers and unloads the workspace without deleting
it. Signing back into the same account restores it; another account cannot browse
it. Credentials remain in platform secure storage, not these directories.
Only one account workspace is open at a time; startup opens none until login
validation succeeds. A network failure on cold startup leaves the login gate
closed, with a retry/check-session action. A transient maintenance failure after
successful login preserves that account's active workspace.

Older builds used unowned shared data. This release deliberately does not
automatically migrate, attach, or delete the old root-level database, preferences,
offline directory, or pending restore. Accounts start fresh rather than risk
revealing someone else's data. An explicitly selected backup can still be
imported into the currently signed-in account; downloads and credentials are
never restored from an archive. The separate developer demo retains its
explicitly isolated storage and does not bypass the production login gate.

The production app starts with live Bilibili discovery. It includes no bundled
demo recordings, demo provider, fixture entry points, or demo picker.
The separate developer demo build offers **Library → Open demo album → Play album**.
Live failures **never** substitute demo results. The demo is an original
three-part spoken story, **The quiet station**.
Its text, generated Windows speech recordings, and attribution are in
`assets/demo/`. The separate 30-second musical decoder-test assets remain in
`assets/audio/`; reproduce those with `python3 tool/generate_demo.py`.

The initial Windows bundle and its SHA-256 sidecar were delivered locally as
`%USERPROFILE%\Downloads\BPlayer-prototype-20260920.zip`. The extracted application
is in `%USERPROFILE%\Downloads\BPlayer-prototype-20260920\Release\`.
See [the prototype plan](plan/initial-prototype.md#delivery-2026-09-20) for
the build identity, evidence, and remaining hardware/live-service gates.

The history/localization update is packaged as
`%USERPROFILE%\Downloads\BPlayer-0.2.0-windows-x64.zip`, with an extracted
`BPlayer-0.2.0-windows-x64\Release\bplayer.exe` and a SHA-256 sidecar.
Its contents were verified, but the extracted release launch was blocked by
Microsoft Defender ASR rule `C1DB55AB-C21A-4637-BB3F-A12568109D35`
("Use advanced protection against ransomware"). No exclusions or security
policy changes were made. This launch gate needs owner/administrator review;
the packaged release is not claimed to have passed its launch smoke test.
Close the old application before using an approved newer version.

## Listening history and playback order

**History** offers two views:

- **Albums:** one recent-listening entry per album. **Resume listening** restores
  that album's last chapter and position, using its current local chapter order.
  The same source in two albums has independent resume positions.
- **Timeline:** successful listening sessions, newest first, independent of
  album grouping. Replaying a timeline entry resumes its saved track snapshot
  and position as a single-track queue, not its former album.

Choose **Sequential**, **Repeat album**, or **Shuffle** on an album-history
entry or in the player. Album mode choices survive restart. Sequential stops
at the end; repeat wraps to the first chapter; shuffle visits all chapters
before another cycle and Previous follows listening order. Explicit queue
selection preserves the album context. Failed playback attempts and merely
restoring the application do not create listening events.

History stays local and bounded: up to 200 album entries and 1,000 timeline
entries, with paged timeline loading. Removing album history forgets its resume
positions but preserves the timeline and playback-mode choice. Removing timeline
history preserves album resume. Neither operation deletes albums, audio files,
or bookmarks. Clear actions require confirmation.

Deleting an **album** is different: it stops that album's current playback,
clears its queue and its album-owned timeline/resume records. Other albums'
history, even for the same source, and standalone timeline plays remain.
The upgrade also removes orphaned timeline records left by albums deleted in
older versions. Original audio files and other albums are not deleted.

An existing library retains its albums and tracks during migration. Older releases did not
record listening timestamps, so the upgrade does not invent historical events.
If the last chapter was removed or its source changed, select another chapter
explicitly instead of silently resuming the wrong content.

The player shows the **complete queue**, lazily rendered and initially positioned
at the current chapter. Scroll in either direction or use **Show current chapter**
to return to it. During source loading or an uncached seek, conflicting playback
controls are disabled until the operation finishes. A failed operation stops
native audio rather than leaving sound playing behind a frozen progress display.
Loading timeout and network errors remain explicit; retry preserves the requested
position, and seeking while paused does not start playback.

## Followed creators

The desktop shell is centered and capped at 1,600 logical pixels; its main
reading/browsing column is capped at 1,000 pixels. The navigation rail and
350-pixel player pane stay within that shell rather than moving to opposite
edges of an ultrawide monitor. Compact layouts still use the available width.
The browsing pane keeps its state when resizing directly between desktop and
phone-shaped windows, including the selected Following tab.

Open **Discover -> Following** and sync your existing Bilibili following list.
The signed-in account is identified automatically; no own-account UID is needed.
Select a creator to browse **Videos** or **Playlists**, then preview/import into
a local album using the same chapter-selection workflow as search. Search
results and playlist previews also link directly to the creator page within
the signed-in workspace, and Back restores the
original search position.

Lists are paginated and retain only the current page: 50 followed creators,
30 videos, or up to 20 seasons plus 20 series. The name filter searches the
**currently loaded following page**, not the entire account. Use previous/next
pages to browse more. Refresh is explicit; the app does not change who you follow
unless you explicitly choose **Follow** or confirm **Unfollow** on a creator
page. Those authenticated actions use Bilibili's CSRF-protected consumer-web
relationship API; the app does not persist your following graph. Logout,
account changes and session revalidation clear account-scoped browsing data.
Provider login, privacy and risk-control failures remain visible instead of
becoming an empty successful result.

Star a creator to save an explicit **Local favorite**. Unlike the account's
following pages, these bookmarks (creator UID, display name and avatar) persist
on this device for that account across logout. **Local favorites** filters
that account's saved creators across pages after sign-in, and never
changes Bilibili follow relationships. The list is limited to 200; unstar to
remove one. Unsaved following-page data is still cleared on account changes.

## Explicit album source sync

New Bilibili album imports default to the source album/video title, editable
before saving. A complete import stores a canonical typed source identity and
the full upstream snapshot, including chapters excluded during selection.
Existing albums without this provenance stay local-only; their origin is never
guessed from the first track. Merging chapters into another album does not
replace that album's provenance.

In album options, choose **Preview source sync** to fetch and compare additions,
missing chapters, metadata and order with the last confirmed source snapshot.
Cancel leaves everything unchanged. **Apply source sync** atomically advances
the baseline and album: append genuinely new chapters, update only unchanged
metadata fields, and preserve local titles, edits, chapter order, additions and
exclusions. Missing upstream chapters stay unless you explicitly check removal;
source ordering is also opt-in. Excluded/removed chapters are remembered across
source disappearance/reappearance (up to 5,000 exclusion identities per album).
Changed/deleted albums invalidate an open preview instead of overwriting edits.
Applying source sync does not stop, restart or silently replace an active
playback queue. That playback retains its existing chapter/metadata snapshot,
including chapters deliberately removed from the saved album. The preview and
album page explain this state; use **Play album** again to adopt the new snapshot.

Sync never runs at startup or on a timer, and never resolves or persists media
URLs. Fetches are bounded to 100 videos / 500 expanded chapters. Truncated,
ambiguous-empty, inaccessible or failed source reads cannot advance the
baseline or delete chapters; only an explicitly confirmed zero-count collection
can preview removal of every chapter. Pagination is a best-effort snapshot of
an unstable upstream service, not a server-provided transactional revision.

For synthetic native visual evidence, `tool/sync_favorites_fixture.dart` opens the
real source-sync preview with additions/removals/metadata/order changes. Set
`BPLAYER_FIXTURE_SURFACE=favorites` to show explicitly saved creators from
different pages, `BPLAYER_FIXTURE_SURFACE=import` for the genuine import preview
and editable name flow, or `BPLAYER_FIXTURE_LOCALE=zh` for Chinese. The default
surface is `sync`. It uses only
in-memory fixtures and original artwork, never a live account or user library.

## Cache and saved audio

**Offline -> Cache & storage** measures the artwork memory cache, incomplete
downloads, and saved audio separately. **Clear cache** asks for confirmation,
then evicts cached artwork and discards incomplete download files and recovery
records. An interrupted download must start again after clearing. Visible covers
can reload; the native player's active streaming buffer is deliberately left
alone so listening is not interrupted.

Native streaming uses bounded RAM caching, not libmpv's default append-only
disk cache: up to 16 MiB forward and 4 MiB backward per demuxer, with a
30-second read-ahead target. Video with separate audio has two demuxers;
these limits are not a total-process memory cap. HTTP range seeks still fetch
uncached positions on demand.

Clearing does not delete saved audio, original imported files, albums, local
favorites, history, or credentials. Saved audio is limited only by available
device storage and can be removed individually with confirmation. An active
transfer blocks cleanup. A saved copy currently selected in the player cannot
be removed until another chapter is selected, including when paused. Storage
scans are explicit and asynchronous, not periodic or part of widget rendering.

## Appearance and compact playback

Choose **Settings -> Appearance** for Spotify-inspired green or Bilibili-inspired
pink/blue, plus system, light, or dark brightness. Both choices are saved locally.
The palettes seed accessible Material color schemes rather than placing low
contrast brand colors directly behind text. These are independent color
inspirations, not official branded interfaces or endorsements.

Palette research checked on 2026-09-21:

- Spotify green `#1ED760`, from its
  [developer design guidelines](https://developer.spotify.com/documentation/design)
  and [first-party palette](https://developer-assets.spotifycdn.com/images/guidelines/design/colors.svg).
- Bilibili pink `#FB7299` and blue `#00A1D6`, observed in the
  [first-party header asset](https://s1.hdslb.com/bfs/seed/laputa-header/bili-header.umd.js)
  referenced by its [About page](https://www.bilibili.com/blackboard/aboutUs.html).
  This is observed public styling, not a formal published palette specification.

On compact now-playing screens, the cover is a labeled play/pause button and
is disabled during playback transitions. The normal transport controls remain.
The car icon immediately opens **Simple car mode** without a dialog; its large
exit icon and system Back leave immediately. Video switches safely to audio,
including during a pending selection. A static circular cover, title and
progress accompany large play/pause, previous/next and 15-second controls.
Tap the cover or non-control background to toggle once; seek/transport/exit
gestures never also toggle the page. Large text and landscape use a single
fallback scroll. No library browsing, editing or video appears in this mode.
Set up while parked and stop safely before browsing or editing. This manual
screen does not detect driving, keep the screen awake, guarantee driving safety,
or claim vehicle certification. Prefer headset/vehicle controls while driving.

## Mobile background audio and Bluetooth

Android/iOS now have real `audio_service` media controls and `audio_session`
focus/interruption integration, with Android foreground-media service and iOS
background-audio configuration. Screen lock/backgrounding does not dispose the
player. System play/pause, seek, next/previous and metadata use the same player
controller as the app; there is no second playback engine. On Android, active
playback remains owned by the foreground media service when the app's recent
task is removed. Remote playback holds a playback-scoped Wi-Fi lock while active
and refreshes its ephemeral URL once after a transient transport failure.
Force-stop and OS process termination still stop playback.

Android release builds retain the notification and transport icons loaded by
`audio_service` through resource names. The release workflow checks the packaged
APK for these resources: missing icons can prevent the entire Android playback
state update, including foreground-service activation, not just hide a button.
For native release-mode reproduction and local/streamed screen-off verification,
see the [Android playback debugging workflow](.github/skills/android-playback-debugging/SKILL.md).

Disconnecting a headset pauses playback. Reconnect can resume only a pause
caused by route loss, for the same eligible output within ten minutes, after
focus and route revalidation. Manual pause, a different route, sleep expiry,
errors and unresolved interruptions cancel automatic resume. Android 13+ uses a
native anticipated-media-route query; earlier Android versions deliberately
require manual or headset/car play because a connected-device list does not
prove the selected audio route. iOS checks actual audio-session output identities.

**Physical-device behavior still requires validation.** The Android workflow
above exercises real native media sessions on an emulator; it does not certify
Pixel battery management, Bluetooth routes, or iOS lifecycle behavior. This is
standard Bluetooth media-control support, not a Tesla app or Android
Auto/CarPlay certification. Phone, headset, OS and vehicle firmware can differ;
force-stop, process termination and OS battery restrictions are not bypassed.
See the [mobile release checklist](plan/initial-prototype.md#mobile-media-session-implementation-and-release-gate)
before distributing a mobile release.

## JSON backup and restore

Open **Settings -> Backup and restore**. BPlayer exports a versioned `.json`
backup and imports it through the platform file picker on Windows, macOS,
Android, and iOS. The picker starts in the user's Downloads folder by default;
the user can select another location. Older `.bplayer-backup` files remain
importable for compatibility.

There is no automatic synchronization, background polling, account connection,
or conflict merging. To move a backup through a cloud drive, export the JSON
file and use the provider's official app or OS file provider.

The versioned JSON archive contains albums and chapter order, source-sync
baselines and exclusions, creator favorites, bookmarks, album-specific resume
positions, playback modes, and bounded listening history. Version 2 includes
source-sync metadata and creator favorites. Version 1 backups remain readable;
restoring one preserves existing creator favorites because it contains none.
It excludes credentials, cookies, cloud tokens, offline files, cached artwork,
local audio paths, and device preferences such as language. Local chapter titles
remain, but their audio must be imported again. **Archives are not
password-encrypted** and contain personal listening history: use private folders.
SHA-256 detects accidental corruption; it does not authenticate an untrusted
backup. Only restore files you trust. Exports and downloads are capped at 32 MB.

Restore is deliberately **replace-on-next-launch**, not a live database swap:
the current player keeps running without interruption. You can cancel the
scheduled restore before restarting. Changes made after scheduling will also
be replaced. At startup the complete archive is validated and the allowed
tables are replaced in one SQLite transaction, with a local pre-restore recovery
copy committed in the same transaction. Interrupted restores are idempotent;
failed restores remain cancellable from the backup page. **Export pre-restore
recovery** exports the previous library as a portable archive. Original media
files are never deleted; restored libraries do not inherit old download-path
associations. Only the latest pre-restore recovery copy is retained.

For deterministic native UI evidence, build the isolated fixture with
`flutter build windows --flavor demo -t tool/backup_fixture.dart` in the
Windows-local workspace. It uses an in-memory backup and never reads user data.

### Keeping the Bilibili account signed in

Session maintenance runs after the first frame, on foreground resume, and before
authenticated Bilibili API use. It is single-flight and throttled to one attempt
per 15 minutes while the app runs; there are no periodic/background keepalive
timers, automatic file transfers, or automatic login dialogs. Local playback and
the library do not wait for startup network checks.

Bilibili checks cookie-refresh eligibility at most once per 24 hours after a
successful check (persisted across restarts), and rotates only when requested by
the server. Replacement cookies and the refresh token are saved to secure storage
before confirming invalidation of the old session. Pending confirmation survives
restart. Network/storage failures remain visible without discarding a validated
login; unresolved confirmation failures require retry or reauthorization.
Legacy saved sessions without a refresh token can be validated but need a fresh
QR login to enable renewal.

This is best-effort sign-in continuity, not a promise of permanent authorization.
Provider revocation, security policy, and long inactivity can require login
again. Each device keeps independent credentials; JSON backups never transfer
them. Maintenance cannot run while the OS suspends or terminates the app.

Protocol references checked 2026-09-21:
[Bilibili cookie refresh (community documentation, not an official API contract)](https://github.com/bilibili-plugins/bilibili-api-collect/blob/master/docs/login/cookie_refresh.md).
The authenticated live probe remains read-only. Android/iOS/macOS native SDK
behavior still requires device validation before release.

## Language

English is the default, including on Chinese-language systems. Choose
**Settings -> Language -> 简体中文 / English** to change the entire application;
the explicit choice is saved locally and restored before the main screen.
User-created titles, imported source metadata, and the original demo story are
not machine-translated.

Saved Bilibili sessions are restored automatically after the first library
frame, without delaying startup on a network request. An unavailable validation
endpoint reports an account error without deleting the saved credentials;
an explicitly expired session still requires a new QR login.

UI, accessibility labels, statuses, errors, counts, numbers, and dates use
Flutter `gen-l10n` resources in `lib/l10n/app_en.arb` and `app_zh.arb`.
Domain failures carry stable message identities; their safe English diagnostic
text is not used as a translation lookup key. After changing resources, run
`flutter gen-l10n`; generated Dart files are ignored by Git. Add both
translations together and retain typed placeholders/plural forms.

## Development

### Local development signing (not public trust)

`.github/scripts/sign-windows-dev.ps1` creates a separate release copy and adds
an Authenticode SHA-256 signature to **our `bplayer.exe` only**. It leaves
third-party DLLs and the original release unchanged. From Windows PowerShell:

```powershell
& .github/scripts/sign-windows-dev.ps1 `
  -ReleaseDirectory C:\path\to\runner\Release `
  -OutputDirectory "$env:USERPROFILE\Downloads\BPlayer-dev-signed\Release" `
  -CreateCertificate
```

This creates a one-year RSA-3072 code-signing certificate named
`BPlayer Development` in `Cert:\CurrentUser\My`, with a **non-exportable private
key**. Keep the thumbprint printed by the script; for later builds, use
`-CertificateThumbprint THUMBPRINT` instead of `-CreateCertificate`. Each output
directory must be new. Windows SDK x64 SignTool is required.

The bundle includes the public `BPlayer-Development.cer` and a
`development-signing.json` report; neither contains the private key. No PFX is
exported or committed. The signature is not timestamped and this certificate
is not intended for long-lived public releases.

**Signing is not a trust-store installation.** This script does not import
certificates into Root/TrustedPublisher, change Defender rules, add exclusions,
or launch the executable. Windows still reports the self-signed chain as
untrusted (`Get-AuthenticodeSignature` can report `UnknownError` with an
untrusted-root explanation); `signtool verify /pa` therefore does not pass.
The owner has since launched the self-signed build successfully, but this does
not establish public trust or guarantee another machine's Defender decision.
Public distribution needs an approved trusted signing service or Store distribution.

The current development-signed package is listed at the start of this README.
Earlier packages remain unchanged. New builds are not automatically launched
against the owner's production library.

Pinned validation SDK: **Flutter 3.47.5 / Dart 3.13.4**, stable framework
`6a19cca56475dbfba1478ee68d7bd0c2ef891da1`. `pubspec.lock` pins package versions.
Windows requires Visual Studio's **Desktop development with C++** workload.
No Android SDK is required for this Windows development cycle.

Select checks using [the change-scoped development skill](.github/skills/flutter-dev-cycle/SKILL.md).
UI/widget flows and visual checks are required only for UI-affecting changes.
Release/CI-only changes use focused script/workflow checks and relevant package
builds; non-UI logic and native changes use their affected tests. The commands
below describe the broad cycle, not a mandatory checklist for every change.

```sh
flutter pub get
dart format --output=none --set-exit-if-changed lib test integration_test
flutter analyze
flutter test --flavor demo
flutter test test/production_boundary_test.dart
flutter test integration_test/native_playback_test.dart -d windows --flavor demo
flutter build windows --release
```

### Pull request and visual regression checks

`.github/workflows/ci.yml` runs on every PR targeting `main`, pushes to `main`,
merge-queue requests, and manual dispatch. Its stable checks are **Application
tests** and **Visual regression**. Both use Windows Server 2022 and the pinned
Flutter SDK above. Application tests check formatting, analysis, the existing
unit/contract/widget suite, the production asset boundary, release tooling, and
native test-environment isolation. A separate step in **Application tests** runs
the `journey`-tagged suite; the general suite excludes that tag to avoid running
the journeys twice. These checks do not run authenticated/live probes.

### User journey tests

`test/journeys/app_journeys_test.dart` drives the real account gate and application
shell in **22 journeys** at **390x844** and **1280x800**, using taps, text entry,
drag gestures, keyboard actions, navigation, and app restarts. It covers:

- Discover: empty results, provider error and retry, pagination, preview,
  selected-chapter import, and return to the retained search.
- Library/album: create, merge, rename, drag reorder, remove a chapter,
  and cancel/confirm deletion while playing.
- Player/queue: seek, skip, speed, sleep timer set/cancel, bookmark save/jump,
  chapter selection, keyboard transport, and resizing without reopening audio.
- History: persisted chapter/position, album resume and loop mode, and clearing
  the timeline without deleting albums or stopping playback.
- Offline: selected downloads, restart, playback with the original file absent,
  and cancel/confirm removal without deleting the library.
- Recovery: missing-file playback/download errors followed by an explicit
  selected-download retry and successful offline playback.
- Account/Settings: expired QR retry, logout during playback, account isolation,
  returning to retained account data, and persisted theme/language changes.
- Following/playlists: sync, local creator favorite, follow/unfollow confirmation,
  creator-to-import navigation, playlist browsing/filtering, and favorite persistence.
- Backup: real JSON export, restore preview/cancel, schedule/cancel, and applying
  a staged restore on restart.
- Video preview: fullscreen/back, single-surface ownership, and no history writes.

Authentication, catalogs, file-picker choices, and native media output are
deterministic injected test adapters. SQLite, account directories, preferences,
local download copies, and backup serialization use the real implementations in
test-owned temporary directories. No live account, network, credentials, audio
device, or production application data is used. These are application-level
widget journeys, **not** proof of native decoding or Android/iOS lifecycle
behavior. Existing native integration tests and visual goldens remain separate.

Run with the pinned Windows Flutter SDK (from WSL, use the isolated Windows
workspace described below):

```sh
flutter test --no-pub --flavor demo --tags journey test/journeys --reporter expanded
```

### Visual baselines

The visual check compares 48 deliberate golden fixtures in
`test/visual/goldens/` with Flutter's strict pixel comparator. It covers empty and
populated Library, album, player, queue, Offline overview and chapter states,
Discover, Settings, buffering, and playback-error screens. Every scene runs at
390x844 and 1280x800 in English
light mode and Chinese dark mode with 200% text. Album/player also run at 360x800
with 200% English text and 700x900 in Chinese. The fixtures use an in-memory
library, fake playback, fixed progress, and a vendored Latin/CJK font; no account,
network artwork, audio hardware, or host-installed text font is required.

The test-only `NotoSansSC.ttf` is the unmodified `NotoSansSC[wght].ttf` from
[`google/fonts` at `e44c4b011a820c2cbe2fd2cfa8052037d7edb571`](https://github.com/google/fonts/tree/e44c4b011a820c2cbe2fd2cfa8052037d7edb571/ofl/notosanssc),
under the adjacent SIL Open Font License (`test/visual/fonts/OFL.txt`). Its
SHA-256 is asserted by the suite. It is not a Flutter application asset and is
not shipped in production.

Missing baselines and pixel differences fail the job. On mismatch, download the
`visual-differences-*` Actions artifact for expected, actual, and diff images.
CI never regenerates baselines or accepts a percentage of changed pixels.
These are Flutter widget snapshots, not native-window screenshots or evidence
of mobile lifecycle behavior. Existing responsive/interaction tests complement
the pixel checks.

To compare locally on Windows with the pinned SDK, from the repository root:

```powershell
flutter pub get --enforce-lockfile
flutter test --no-pub --flavor demo --tags visual test/visual
```

For an intentional visual change, update only the affected cases, inspect every
changed PNG, and commit the reviewed baselines with the change:

```powershell
flutter test --no-pub --flavor demo --tags visual test/visual `
  --plain-name compact-en-light-player --update-goldens
```

From WSL, `.github/scripts/flutter-win.sh bootstrap` stages the checkout and
`.github/scripts/flutter-win.sh path` prints the isolated Windows directory.
Run the commands there and copy only reviewed golden baselines back to the
checkout. Golden tests are Windows-only; ordinary Linux tests do not validate
these baselines. SDK/font upgrades require reviewing their visual impact.

**Merge enforcement:** the workflow reports failing checks, but reporting alone
does not prevent merging. Once the private repository's GitHub plan supports
branch protection/rulesets, require **Application tests** and **Visual regression**
from GitHub Actions on `main`, preserving any other protection rules. Until
then, merges must be held manually when either check fails. PR jobs have
read-only repository permissions, do not receive release secrets, and do not
write or automatically approve baseline changes.

### Production and demo builds

The default entry point is `lib/main.dart`; a normal release excludes the
`demo`-flavored `assets/audio/`, `assets/demo/`, and `assets/video/` directories. Demo providers
are injected only by tooling outside the production import graph.
The separate demo build uses `tool/demo_main.dart` and `--flavor demo`:

```sh
.github/scripts/flutter-win.sh build  # production
.github/scripts/flutter-win.sh demo  # explicitly separate developer build
```

With the pinned SDK, Windows outputs are respectively
`build/windows/x64/runner/Release/` and
`build/windows/x64/demo/runner/Release/`. The demo has its own library,
preferences, downloads, and secure-storage session key; it never uses the
production account session. Import preview is a real feature and remains in
production; screenshot/performance fixtures are not.

The bridge cleans the isolated Windows build outputs before production assembly:
Flutter's shared incremental asset directory can otherwise retain recordings
after a demo-flavor build. It still checks the resulting production assets,
rather than deleting forbidden files to make an audit pass. Packaging defaults to
production and refuses demo assets; pass `-BundleKind demo` only when intentionally
packaging the separate demo release. The boundary test inspects the actual
asset manifest both with and without the demo flavor and checks the production
source import graph.

For an opt-in, deterministic large-library profile scenario:
`flutter run -d windows --profile --flavor demo -t tool/performance_fixture.dart`.
This creates one clearly labeled 500-chapter demo album in a separate
`performance-fixture` data directory, not the normal local library. It does not
autoplay.

For deterministic native screenshots or optional audible smoke, use the isolated
demo entry point (its SQLite data is separate from the normal library):

```sh
flutter run -d windows --flavor demo -t tool/demo_fixture.dart \
  --dart-define=BPLAYER_FIXTURE_SURFACE=player \
  --dart-define=BPLAYER_FIXTURE_PLAY=true
```

`BPLAYER_FIXTURE_SURFACE` accepts `library`, `album` (default), `player`,
`discover`, `offline`, or `account`. Playback defaults to paused; set
`BPLAYER_FIXTURE_PLAY=true` to exercise actual decoding. `offline` creates a
verified owned-audio copy. `BPLAYER_FIXTURE_DARK=true` selects dark theme;
otherwise screenshots use light theme. No fixture requests Bilibili credentials
or silently replaces live results.

From WSL, use the checked-in `.github/scripts/flutter-win.sh` bridge; its
`verify` action runs the full native Windows cycle, including UI flows; use
narrower checks for changes that do not affect UI.
The bridge detects Windows Flutter on PATH or the scoped installation at
`%LOCALAPPDATA%\BPlayerToolchain\flutter` and stages source under
`%LOCALAPPDATA%\BPlayerBuilds`. `flutter-win.sh path` prints that build directory.
Keep Windows and Linux Flutter caches separate. A scoped Linux SDK under
`.tools/flutter` can run analysis and unit/widget tests; those tests do **not**
prove native Windows playback.

Native bridge invocations also isolate and clean `TEMP`/`TMP` per command.
This prevents a media_kit debug hot-restart pointer file from surviving into
a later process that reuses the same Windows PID; production/profile builds
do not use that debug pointer holder. The environment scope and failure cleanup
can be checked with `.github/scripts/test-native-environment.ps1`.

Additional native evidence commands:

```sh
.github/scripts/flutter-win.sh decode
.github/scripts/flutter-win.sh streaming
.github/scripts/flutter-win.sh video
.github/scripts/flutter-win.sh frames
```

`decode` runs actual libmpv decoding into a WAV file and verifies non-silent PCM;
it works without a speaker. It is **not an audible-output test**. The default
`integration`/`verify` actions still include the speaker-backed
`native_playback_test.dart`, which requires an available Windows audio endpoint.
A disconnected Remote Desktop session may remove that endpoint. The app reports
this explicitly; reconnect with audio enabled or attach an output device before
running the hardware test. The shipping app always uses normal audio output,
never a silent or file-output fallback.

`frames` uses `flutter drive --profile` for the real Windows 500-chapter
scrolling test. Its frame report is printed as `BPLAYER_FRAME_EVIDENCE` and
exported by the integration driver.

For captures on a disconnected desktop, set `BPLAYER_CAPTURE_DIR` in the Windows
process environment when launching a `tool/demo_fixture.dart` profile build.
The fixture exports the actual Windows Flutter render tree after viewport
changes. These are labeled native Flutter framebuffer captures, not OS
compositor screenshots; neither should be confused with synthetic mockups.

The release directory must retain all DLLs, Flutter `data/`, plugin/native
assets, and the executable. SQLite uses `sqflite_common_ffi` on Windows and
Linux, with the `sqlite3` package's native asset; mobile/macOS use `sqflite`.
The media library comes from `media_kit_libs_video`; audio-only playback does
not allocate a video controller or surface.

### Manual cross-platform releases

Run the **Release** workflow from the `main` branch in GitHub Actions; no version
input or manual version bump is needed. The workflow reads all release tags and
releases (including drafts) in both repositories, then increments the latest
semantic version's patch and the highest build number independently:
`0.7.4+11` becomes `0.7.5+12`, then `0.7.6+13`. The `version` in `pubspec.yaml`
is a minimum for each component (semantic version and build number), so raising it can start a
new minor or major release. With no release history, that minimum is used,
with a build number of at least 1. Release automation does not commit version
bumps to `main`.

The allocated version is embedded in every native build and used for its
filenames, release tag, and public download manifest. A successful run creates a
prerelease tagged `bplayer-v<version>` in both this private repository and the
public `phoenixzqy/phoenixzqy.github.io` app repository, with Android APK/AAB, iOS IPA,
macOS app ZIP, and Windows x64 ZIP assets plus SHA-256 manifests. It then
validates and updates the public `/releases/bplayer/latest/manifest.json` used by
the Pages download UI. Dispatches from branches other than `main` are rejected.
Runs are serialized. Before publishing, the workflow checks both repositories
again and rejects collisions or stale retries rather than replacing a newer
download-page entry. A failure before publication does not consume a version;
leftover tags or drafts do count as used. Re-running failed jobs retains the
original allocation; if another release has overtaken it, start a new workflow
dispatch instead. Re-running all jobs allocates again and rebuilds all packages.
History lookup failures stop the run instead of guessing a version. Keep the
newest release/tag when managing history manually; retention preserves it.

Cross-repository publishing uses a GitHub App installed only on
`phoenixzqy/phoenixzqy.github.io` with Contents read/write permission. Store its
client ID in the BPlayer Actions variable `PAGES_RELEASE_APP_CLIENT_ID` and its
complete PEM private key in the Actions secret
`PAGES_RELEASE_APP_PRIVATE_KEY`. The workflow exchanges those credentials for a
short-lived installation token; do not store a generated token.

Release signing requires these additional BPlayer Actions values:

- variable `ANDROID_KEY_ALIAS`;
- secrets `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, and
  `ANDROID_KEY_PASSWORD`;
- secrets `WINDOWS_SIGNING_PFX_BASE64` and `WINDOWS_SIGNING_PASSWORD`.

Android uses a persistent self-signed release keystore, producing an installable
APK and a signed AAB. Windows uses a persistent `CN=BPlayer Development`
self-signed Authenticode certificate. Keep both private identities stable so
future builds retain their publisher identity. iOS and macOS are ad-hoc signed;
the iOS IPA still requires authorized signing and provisioning before
installation, while macOS is not notarized. These remain development artifacts,
not publicly trusted store distributions.

Workflow transfer artifacts expire after one day; the release assets are the
durable copies. After each successful publish, only the newest 20
`bplayer-v*` automated releases and their tags are retained in each repository.
Other releases and tags are not pruned.

## Features and boundaries

| Area | Implemented |
|---|---|
| Library | Create, rename, delete, import, select chapters, merge without duplicate identities, remove/reorder chapters |
| Player | Native decode, queue, previous/next, seek, ±15 seconds, 0.75–2× speed, sleep timer, bookmarks, persisted resume; one fresh resolution on expiry-shaped CDN failure |
| Persistence | SQLite albums, stable references, progress, last track, bookmarks, offline references |
| History | Album-owned resume and playback modes; chronological session snapshots; paged local history, remove/clear controls |
| Offline | Authorized local/demo copies and explicitly granted HTTPS downloads; one active job, a 200-item queue bound, available-device-storage capacity, recoverable partials, validator-aware range resume, SHA-256/container checks, atomic publication |
| Discovery | Video keyword search, linked collections, creator collection browsing, BV/video/page import, accessible favorites/seasons/series |
| Account | QR generation, bounded polling, secure session storage, throttled startup/resume maintenance, daily conditional cookie renewal, explicit check and local logout |
| UI | Responsive navigation/player panes, bounded cover artwork, keyboard and 200% text coverage |
| Language | English default, persisted English/Simplified Chinese selection, localized UI and typed failures |

**Not implemented:** arbitrary download-URL import,
arbitrary short-link redirects, automatic
upstream album refresh, or remote queue synchronization. Source refresh is
deliberate and previewed for albums with provenance, not automatic.
Bilibili **audio** downloads require fresh affirmative download permission.
Unknown or restricted cases remain unsupported; no download bypass is attempted.

The queue follows local album order; edit that order in the album. Bookmarks
are available from the now-playing panel. Space toggles playback outside text
inputs; Ctrl+Left/Right seek 15 seconds. Native device volume remains the
system's responsibility.

## Bilibili protocol status

This is an **unofficial consumer web adapter**, not an official Open Platform
integration. Community documentation was reviewed **2026-09-20**:

- [Official Open Platform documentation](https://open.bilibili.com/doc)
- [Community API collection](https://github.com/bilibili-plugins/bilibili-api-collect)
- [WBI signing](https://github.com/bilibili-plugins/bilibili-api-collect/blob/master/docs/misc/sign/wbi.md)
- [Web QR flow](https://github.com/bilibili-plugins/bilibili-api-collect/blob/master/docs/login/login_action/QR.md)

**Search supports videos and collections, with different scopes.** Videos use
global keyword search. **Find collections linked to videos** checks up to five
additional video metadata records per click and lists their real UGC collections,
deduplicated. **Creator collections** browses a creator UID/space URL, with a
title filter over loaded pages. It is not advertised as a global playlist search:
no verified global creator-playlist keyword endpoint was found. Pasting
favorites/season/series/video links still works independently of search.

Video search can include classroom promotional cards (`type=ketang`) even when
`search_type=video`; these non-video cards are excluded rather than breaking
all search results. Malformed actual video identities still fail explicitly.
This mixed shape was reproduced with the authorized signed-in Windows probe.
Search rows also show the play, favorite, danmaku, and comment counts returned
on that same result page. The community search response documentation was
reviewed **2026-09-21**. Creator follower and video like counts are not included
because this endpoint does not supply them; avoiding per-result profile requests
keeps search bounded to one request per page. The provider's opaque
`rank_score` is not presented as a user-facing rating.

Video and collection covers are cached display metadata, separate from media
URLs. Existing records without covers keep placeholders until reimported or
explicitly updated. Artwork uses a credential-free, redirect-disabled HTTPS
client: four concurrent transfers, 2 MiB response limit, maximum 512px decode,
and a separate 48-image/12 MiB cache. Collection covers are stored with the
album snapshot; a chapter cover is the fallback.

No official consumer-web sandbox was verified. Deterministic injected HTTP
fixtures cover signing, search, multipart videos, collection imports, permitted
audio selection, cookie boundaries, QR transitions, and failures. They are not
claims of successful real-account authentication. An earlier anonymous metadata probe
from the implementation host returned **HTTP 412, text/html** on 2026-09-20;
anonymous availability was not established on that host. With the owner's
explicit permission, the separate Windows `flutter-win.sh live` probe has since
restored the existing secure session and verified video search, creator
collection browsing, hour-long audio metadata, and an actual 206 byte-range
response. It also exercises native half-hour seeking and atomic resume with
temporary non-silent PCM evidence; it never opens the user's library, writes
the vault, logs account details/media URLs, or retains decoded samples.

Accepted source examples:

```text
BV1xx411c7mD
https://www.bilibili.com/video/BV1xx411c7mD?p=2
https://space.bilibili.com/123/favlist?fid=456
https://space.bilibili.com/123/lists?season_id=456
https://space.bilibili.com/123/lists?series_id=456
https://space.bilibili.com/123/lists/456?type=season
```

Collections are bounded to five pages of 20 videos and 500 expanded chapters;
search is bounded to 25 pages. Oversized collections are rejected explicitly
rather than silently truncated. API shapes, entitlement, privacy, geographic restrictions, and risk
controls can change. Failures remain visible; use Bilibili's official client
for verification or restricted content. No application keys/secrets are shipped.

QR login requires a real person to scan and confirm in the official app.
The QR destination returned by the live API was observed at
`account.bilibili.com` on 2026-09-20, while older documentation showed
`passport.bilibili.com`. Both exact HTTPS origins are accepted for QR display;
this does not extend the API cookie allowlist. The opt-in native Windows probe
`flutter test integration_test/live/bilibili_probe.dart -d windows` verified
generation and the unscanned waiting state. It does not confirm account login.
Credentials go only into platform secure storage, never SQLite or application
logs. Requests do not follow API redirects. Cookies are restricted by their
domain/path and to HTTPS API/passport hosts, plus the exact bounded
`www.bilibili.com/correspond/1/{ciphertext}` renewal route; media CDN requests carry
only Referer/User-Agent, never account cookies. Refresh tokens are retained and
conditionally renewed as described above; expired/revoked sessions may require
a fresh QR. Logout clears this application's local session, not every other
device's Bilibili session.

### Authorized remote downloads

Remote offline storage is a separate capability, never inferred from a playable
URL. `AuthorizedAudioDownloadResolver` performs a fresh permission check before
issuing an ephemeral `RemoteDownloadGrant`; ordinary playback grants no offline
rights. Bilibili requires matching BV/CID identity, normal publication state,
`rights.download == 1`, explicit cache permission (`no_cache == false`), and
explicitly inactive paid/exclusive flags. Missing required fields, protected or
preview media, paid seasons, foreign chapters, and unknown representations are
rejected. Only returned standard AAC DASH audio is saved, not video. Saved audio
works in audio mode; video mode still resolves online video and its audio track.
The separately built demo works entirely offline; arbitrary URL import is not
supported.

Imported local videos reference their original files; keep those files available.
Audio extraction and offline video copies are not implemented. Their chapter
menu shows a disabled **Audio extraction unavailable** entry rather than offering
an unsupported save. Existing supported local audio files can still be copied
without transcoding.

Permission and integrity are separate. An upstream SHA-256 or byte count is
optional; no provider digest is invented. A bounded one-byte range probe
establishes the exact length before bulk transfer. Completed M4A files undergo
bounded audio-only ISO BMFF structure validation and streaming SHA-256 in an
isolate. The locally computed hash protects crash recovery, not provider
authenticity; its recovery record is removed after SQLite publication. Structural
validation is not a full AAC decode test.

`ResumableHttpDownloads` uses credential-free HTTPS with redirects disabled and
DNS-pinned public destinations. Only Referer/User-Agent headers can be forwarded;
Bilibili also restricts media to observed CDN families. Plain HTTP is permitted
only for explicitly enabled loopback tests. It sends
`Range`/`If-Range` with a strong ETag (Last-Modified is allowed only when an
upstream checksum is available), and
verifies 206 start/end/total and response lengths. A 200 fallback truncates the
old prefix; changed validators trigger at most one fresh request. Changed
authorized hashes restart rather than append. Unknown or malformed ranges,
oversized responses, wrong hashes, and wrong audio containers cannot publish.

Cancellation and interruptions retain validated `.part` files and bounded
recovery records. **Offline → Resume download** resolves the stable track again
and obtains a fresh grant/URL. Recovery records contain no playback URLs,
cookies, or authorization headers. Unresumable/orphaned partials are removed.
A transfer URL expiry retries once after fresh permission and URL resolution;
an initial range-probe failure requires deliberate retry. Unknown-size transfers
retain the same single-job and 200-item bounds, with no application-imposed byte
quota.
A final file is hash/container-verified and renamed before SQLite publication;
recovery metadata remains until that database update succeeds, covering a
crash between the two. Removing a download removes its partial state too.

`test/resumable_http_downloads_test.dart` uses an actual loopback `HttpServer`
and original generated PCM bytes to test broken connections, process-style
recovery, ETag/Last-Modified resume, 200 fallback, resource changes, malformed
ranges, cancellation, storage failures, integrity, credential isolation, and controller
state. These tests do not imply authorization to download Bilibili media.
`test/bilibili_media_download_test.dart` and
`test/authorized_audio_download_test.dart` additionally cover the permission
matrix, mode selection, unknown upstream hashes/sizes, audio-only structure,
permission revocation, public-address checks, and cache clearing.

**Research checked 2026-09-21:** the [official documentation landing page](https://open.bilibili.com/doc)
does not establish a consumer-web offline contract. The community
[metadata notes](https://github.com/bilibili-plugins/bilibili-api-collect/blob/master/docs/video/info.md)
describe `rights.download` as “whether download is permitted”; their `no_cache`
description is uncertain, so this adapter requires explicit false rather than
assuming consent. The community
[playback notes](https://github.com/bilibili-plugins/bilibili-api-collect/blob/master/docs/video/videostream_url.md)
document DASH representations and account entitlements. These are observed
unofficial behavior, not a content license. Public yt-dlp
[extractor](https://github.com/yt-dlp/yt-dlp/blob/master/yt_dlp/extractor/bilibili.py)
and [HTTP downloader](https://github.com/yt-dlp/yt-dlp/blob/master/yt_dlp/downloader/http.py)
patterns were reviewed under its [Unlicense](https://github.com/yt-dlp/yt-dlp/blob/master/LICENSE):
separate DASH streams, URL aliases, identity encoding, and validator-aware
range resumption. No implementation code, fingerprint tricks, access workarounds,
app secrets, Python runtime, or yt-dlp executable were incorporated. A tool's
license never grants permission to download someone else's content.

## Source map and performance constraints

```text
lib/app/                      composition, lifecycle, adaptive shell, theme
lib/core/                     typed models and injected contracts
lib/features/library/         user-owned album snapshots and views
lib/features/discovery/       explicit provider selection, search/import
lib/features/player/          transport, queue, resume and isolated progress
lib/features/history/         album and chronological listening history
lib/features/settings/        explicit persisted language selection
lib/features/session/         typed QR state and account view
lib/features/downloads/       bounded offline lifecycle and resume presentation
lib/infrastructure/bilibili/  HTTP, WBI, catalog/resolver, secure session adapter
lib/infrastructure/demo/      deterministic original-audio catalog
lib/infrastructure/playback/  media_kit engine adapter
lib/infrastructure/persistence/ SQLite adapter
lib/infrastructure/storage/   local resolution and authorized HTTP range storage
lib/shared/widgets/           reusable presentation components
lib/l10n/                     English/Chinese resources and presentation helpers
test/                         fixtures, persistence, state, adaptive widgets
integration_test/             real native decoder and restart smoke
```

There are no network requests at startup or paused-player polling timers.
Progress notifications are limited to four per second and persistence to about
once per five seconds plus pause/seek/lifecycle events. Position changes do not
rebuild the library. Lists are lazy; queue previews, search results, albums,
metadata requests, and offline concurrency have explicit bounds.

Widget tests cover 360×800, 390×844, 700×900, and 1280×800 at 100% and 200%
text. Native Windows capture/profile/package evidence is maintained by the
delivery workflow and plan; no mobile certification or invented performance
numbers are implied by these tests.

The opt-in history screenshot fixture is `tool/history_fixture.dart`, with
`--dart-define=BPLAYER_FIXTURE_LOCALE=en` or `zh`. It seeds fictional history in
a separate `history-capture-fixture` data directory, not the user's library,
and never autoplays. Its screenshots demonstrate presentation, not actual
listening events.
