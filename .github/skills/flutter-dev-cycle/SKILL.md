---
name: flutter-dev-cycle
description: Select change-scoped verification for BPlayer from WSL. Use for every implementation change; run UI flows only for UI-affecting changes, targeted checks for logic/native code, and workflow/package checks for release changes.
---

# Windows-first Flutter development cycle

Use Windows as the fast native host. Do not install or configure Android tooling
for routine work. Windows success gives useful confidence in shared Dart,
Flutter rendering, persistence, networking, and desktop plugins; it does not
prove Android/iOS lifecycle, background playback, permissions, secure storage,
or store packaging.

## One-time prerequisite

Windows must have Flutter stable and Visual Studio with **Desktop development
with C++**. From WSL, verify:

```bash
.github/scripts/flutter-win.sh doctor
```

Ignore missing Android tooling for this workflow. Do not mutate the user's
ordinary WSL or Windows environment automatically; report a missing prerequisite
with the official setup link:
<https://docs.flutter.dev/platform-integration/windows/setup>.

The wrapper accepts Windows Flutter on PATH, `BPLAYER_FLUTTER_ROOT` in the
Windows process environment, or the scoped installation at
`%LOCALAPPDATA%\BPlayerToolchain\flutter`. It changes PATH only for its process.

The repository lives in WSL. The wrapper synchronizes source into an isolated
Windows-local directory under `%LOCALAPPDATA%\BPlayerBuilds`. This keeps CMake,
plugin symlinks and Dart package caches separate from Linux. It removes only
previously staged source files absent from the new source manifest, never source
checkout files. Native build outputs are retained in that Windows workspace.
Use `.github/scripts/flutter-win.sh path` to locate it. The wrapper uses a
process-scoped PowerShell execution-policy override for the checked-in script;
it does not modify machine/user policy.

Each native test/drive invocation gets a fresh owned `TEMP`/`TMP` directory,
cleaned after the command with the parent environment restored. Keep this
isolation: media_kit's debug hot-restart pointer file is keyed only by PID, and
Windows PID reuse can otherwise dereference a stale pointer from an earlier
process. This is test-host isolation, not a production playback workaround.

## Change-scoped inner loop

Hosted CI is temporarily paused. Install the local pre-push hook from
[`docs/local-validation.md`](../../../docs/local-validation.md) to run all
preserved CI gates before pushing. This does not replace the change-scoped
inner loop below or require the broader `verify` cycle on each push.

Choose the smallest validation that proves the changed behavior. Do not run the
full `verify` cycle merely because a file changed.

| Changed surface | Required validation |
|---|---|
| Release workflow, CI, or tooling only | Focused script tests and workflow/shell validation. Build and inspect affected package metadata, signatures, or assets when their generation changes. Do not run UI flows. |
| Documentation or instructions only | Check directly related documentation tests if present. No application build or UI flows. |
| Shared non-UI Dart/domain/provider logic | Formatting, analysis, and targeted unit/contract tests. Build when compilation, dependencies, or platform integration is affected. |
| Native playback, storage, networking, or lifecycle | Targeted tests plus the affected real-native integration checks and relevant platform build. No unrelated UI flows. |
| UI, navigation, interaction state, localization, themes, rendered assets, or UI-affecting dependencies | Formatting, analysis, targeted widget/interaction tests at the affected viewports below, and a Windows build. Use screenshot/golden checks when rendered UI changes. |

Determine UI impact by behavior, not just file location: a controller or
dependency change that changes visible state or navigation is UI-related.
Conversely, release numbering and signing changes do not require browsing or
playback UI flows when application behavior is unchanged.

Use the full cycle for broad changes that actually span its surfaces, or when
explicitly requested:

```bash
.github/scripts/flutter-win.sh verify
```

`verify` performs lockfile-enforced dependency resolution, formatting
verification, static analysis, unit/widget tests, Windows integration tests, and
`flutter build windows`. It intentionally includes UI and native flows and is
not the default for release/CI-only or other narrowly scoped work. Do not
replace a required build with tests alone.

Use the affected actions while iterating and for final verification:

```bash
.github/scripts/flutter-win.sh analyze
.github/scripts/flutter-win.sh test
.github/scripts/flutter-win.sh build
.github/scripts/flutter-win.sh integration
.github/scripts/flutter-win.sh decode
.github/scripts/flutter-win.sh streaming
.github/scripts/flutter-win.sh video
.github/scripts/flutter-win.sh frames
.github/scripts/flutter-win.sh profile
```

`decode` is a separate real-native PCM output check for hosts without audio
hardware. It must validate decoded non-silent audio, not merely use a null sink.
It does not replace the speaker-backed integration test in `verify`: when a
disconnected RDP session removes audio endpoints, report that gate as blocked.
`streaming` verifies native resume and uncached range seeks against a bounded
local HTTP fixture. `video` exercises paired video/audio streams and mode
switching on the real native engine. Unit/native fixture checks use the explicit `demo` flavor;
the bridge also checks the production asset manifest without that flavor.
`build` always builds production. `demo` builds the separate demo entry point
and assets under `build/windows/x64/demo/runner/Release/`.
`frames` runs profile-mode integration through `flutter drive`; the installed
Flutter does not support `flutter test --profile`.

The `test` action runs the whole unit/widget suite; for a non-UI change, run
only the affected test files with the Windows Flutter SDK in the isolated
workspace (`flutter-win.sh path`). Likewise, `integration` runs every native
test; prefer a relevant narrower action or test-file selector.

Fix failures at their cause. Selecting relevant tests is not permission to
disable them or ignore failures. Do not suppress diagnostics, update goldens
blindly, or substitute a Linux/web build for a required Windows build.

## Compact viewport contract

For UI-affecting changes, affected screens and major states need widget
coverage at these logical sizes:

- Compact phone: `390 x 844`
- Narrow phone: `360 x 800`
- Medium/tablet: `700 x 900`
- Expanded desktop: `1280 x 800`

The compact phone size is mandatory when validating UI changes, not for
release/CI-only or non-UI changes. Set the
test view explicitly and restore it after each test. Prefer modern
`tester.view.physicalSize` and `tester.view.devicePixelRatio` APIs supported by
the pinned Flutter SDK rather than deprecated window overrides.

Test, at minimum:

- no overflow or clipped primary controls;
- readable current title and chapter;
- reachable play/pause, seek, skip, speed, sleep timer, and queue controls;
- keyboard focus and shortcuts on desktop;
- text scaling and long Chinese/English titles;
- loading, empty, offline, expired-session, unavailable-track, and error states.

Golden tests are host-renderer-sensitive. Pin the Windows Flutter version and
fonts before treating Windows goldens as authoritative. Prefer semantic and
layout assertions for behavior; use goldens for deliberate visual contracts.
For rendered UI changes, also follow
[`flutter-screenshot`](../flutter-screenshot/SKILL.md). Goldens catch
regressions; screenshots provide human-reviewable visual evidence.

## Platform boundary

For explicitly requested Android playback diagnosis, use
[`android-playback-debugging`](../android-playback-debugging/SKILL.md) for the
isolated WSL emulator, release-artifact checks, and native lifecycle probe.
Do not install that toolchain for ordinary shared Flutter work.

Wrap plugins behind interfaces and test shared behavior with fakes. Windows
tests must exercise the real Windows implementation where practical, especially
SQLite, secure storage, filesystem paths, networking, audio playback, and media
controls. Before a mobile release, add real-device Android/iOS validation for:

- background audio and interruption handling;
- lock-screen/headset controls;
- app lifecycle and process restoration;
- network and storage permissions;
- Keychain/Keystore behavior;
- download behavior under suspension and low storage.

## References

- [Flutter Windows builds](https://docs.flutter.dev/platform-integration/windows/building)
- [Flutter testing overview](https://docs.flutter.dev/testing/overview)
- [Integration testing](https://docs.flutter.dev/cookbook/testing/integration/introduction)
- [Testing plugins](https://docs.flutter.dev/testing/testing-plugins)
- [Adaptive and responsive design](https://docs.flutter.dev/ui/layout/adaptive-responsive)
