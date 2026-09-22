---
name: android-playback-debugging
description: Diagnose and verify BPlayer Android media controls, foreground playback, screen-off streaming, and task removal on an explicitly requested isolated WSL/Dev Box emulator. Use for Android-native playback bugs; not routine Flutter work.
---

# Android playback debugging from WSL

Use this in addition to `flutter-dev-cycle` and `flutter-performance-first`,
not instead of the Windows cycle. Install Android tooling only when requested
or when preparing a mobile release. Keep all emulator data synthetic; do not
copy a real account, vault, library, or production signing key to the emulator.

## Scope and permissions

- Backgrounding, screen-off, and removing a recent task must preserve active
  playback through the foreground media service.
- Force stop, Android's active-app Stop action, and actual process death cannot
  preserve uninterrupted audio. Respect them; do not add restart loops.
- A Dev Box does not automatically receive a phone attached to the user's local
  USB port. An emulator is useful evidence, not physical Pixel/Bluetooth,
  battery-management, cellular/Wi-Fi handover, or audible-speaker validation.
- Ask before accepting SDK/system-image licenses or changing KVM permissions.
  Do not expose ADB, the emulator console, or test HTTP ports publicly.

## Isolated toolchain

Use a dedicated root, for example `$HOME/.cache/bplayer-android`, with `sdk`,
`flutter`, `avd`, and `source` subdirectories. Keep environment changes scoped to
the current process:

```bash
export BPLAYER_ANDROID_ROOT="$HOME/.cache/bplayer-android"
export ANDROID_HOME="$BPLAYER_ANDROID_ROOT/sdk"
export ANDROID_SDK_ROOT="$ANDROID_HOME"
export ANDROID_AVD_HOME="$BPLAYER_ANDROID_ROOT/avd"
export PATH="$BPLAYER_ANDROID_ROOT/flutter/bin:$ANDROID_HOME/platform-tools:$PATH"
```

Reuse an existing installation. If tools are missing, install Java 17 and the
Flutter version pinned by `.github/workflows/release.yml`. A shallow checkout of
the verified official Flutter Git tag works when a release archive is
unavailable. Obtain command-line tools from Google's repository metadata and
verify its advertised archive checksum before extraction. Do not run arbitrary
third-party setup scripts.

Read the pinned Flutter SDK's
`packages/flutter_tools/gradle/src/main/kotlin/FlutterExtension.kt` for
compile/target SDK and NDK versions. Install those, platform-tools, emulator,
build-tools, and a Google APIs x86_64 phone image. For example, the verified
Flutter 3.47.5 setup uses compile SDK 36, NDK 28.2.13676358, and build-tools
36.0.0; Android 17/API 37.0 is the emulator runtime, not the app's target SDK.

New command-line tools use slash-separated package names:

```bash
"$ANDROID_HOME/cmdline-tools/latest/bin/android" --sdk="$ANDROID_HOME" \
  sdk list --all
"$ANDROID_HOME/cmdline-tools/latest/bin/android" --sdk="$ANDROID_HOME" \
  sdk install platform-tools
```

Install one package per invocation: `emulator`, `platforms/android-36`,
`ndk/28.2.13676358`, `build-tools/36.0.0`, and
`system-images/android-37.0/google_apis/x86_64` for the example above.
The legacy `sdkmanager` wrapper is deprecated in these tools, and `--licenses`
reports it is no longer needed. License consent is still required before
installation. Gradle may install additional plugin SDK/CMake prerequisites.

### KVM and boot

Verify `/dev/kvm` exists and the current user can open it. On this WSL host,
nested virtualization works; user access initially did not. With explicit
approval, a narrow device-node ACL is preferable to world-writable permissions:

```bash
wsl.exe -d Ubuntu -u root -- setfacl -m "u:$(id -un):rw" /dev/kvm
"$ANDROID_HOME/emulator/emulator" -accel-check
```

The ACL may need reapplication when the KVM device is recreated, including
between emulator launches on this host. Do not silently
change groups, sudo policy, virtualization settings, or unrelated permissions.

```bash
mkdir -p "$ANDROID_AVD_HOME"
printf 'no\n' | "$ANDROID_HOME/cmdline-tools/latest/bin/avdmanager" create avd \
  --name bplayer-api37 \
  --package 'system-images;android-37.0;google_apis;x86_64' --device pixel_7
"$ANDROID_HOME/emulator/emulator" -avd bplayer-api37 \
  -no-window -no-audio -no-boot-anim -no-snapshot \
  -gpu swiftshader -memory 3072 -cores 4 -port 5554
```

Run the emulator as an attached long-running tool session; do not detach it
unless the user explicitly needs it after the CLI session ends. `-no-audio`
disables host sound, not Android AudioTrack or native decoding.

Wait for ADB **and** `sys.boot_completed=1`. First boot may still be busy with
Google components after that property appears. Check launcher responsiveness;
do not misdiagnose an initial System UI/DocumentsProvider ANR as a BPlayer bug.
The default `software` backend can select a different GLES/Vulkan combination.
If the entire guest stalls, compare renderer/guest-clock evidence without
changing production player settings or relaxing native progress assertions.

```bash
adb -s emulator-5554 wait-for-device
adb -s emulator-5554 shell getprop sys.boot_completed
adb -s emulator-5554 shell wm size 780x1688
adb -s emulator-5554 shell wm density 320
```

This yields 390x844 logical pixels. Check `ss -ltnp`: ports 5037, 5554/5555 and
test ports must listen only on loopback. Never use `adb -a`.

## Stage and build the right artifact

Keep Linux Gradle/plugin outputs out of the checkout and the Windows staging
directory. From the repository root:

```bash
mkdir -p "$BPLAYER_ANDROID_ROOT/source"
git ls-files -z --cached --others --exclude-standard |
  rsync -a --from0 --files-from=- ./ "$BPLAYER_ANDROID_ROOT/source/"
cd "$BPLAYER_ANDROID_ROOT/source"
flutter pub get --enforce-lockfile
flutter build apk --debug --target-platform android-x64
```

This copies current tracked/unignored work, not just HEAD. It does not remove
staged files deleted from the checkout; remove only explicitly identified stale
staged files when necessary.

**A debug APK cannot validate release resource shrinking.** Test the published
signed APK to reproduce release-only issues, and build the fix in release mode
with shrinking enabled. For emulator-only release verification, the debug build
above creates a local development keystore:

```bash
export BPLAYER_ANDROID_KEYSTORE="$HOME/.android/debug.keystore"
export BPLAYER_ANDROID_KEYSTORE_PASSWORD=android
export BPLAYER_ANDROID_KEY_ALIAS=androiddebugkey
export BPLAYER_ANDROID_KEY_PASSWORD=android
flutter build apk --release --target-platform android-x64
python3 .github/scripts/check-android-media-resources.py \
  --aapt2 "$ANDROID_HOME/build-tools/36.0.0/aapt2" \
  build/app/outputs/flutter-apk/app-release.apk
```

These are the standard local development credentials, not the release identity.
Never publish this APK, retrieve production secrets for a test, weaken the
fail-closed release signing check, or disable shrinking to obtain a pass.
A signature mismatch requires uninstalling **only the synthetic app on the
owned emulator**; never erase a user's physical-device data.

## Diagnose before changing playback logic

Use bounded, app-specific logs and synthetic metadata:

```bash
adb -s emulator-5554 shell dumpsys media_session
adb -s emulator-5554 shell dumpsys activity services dev.bplayer.bplayer
adb -s emulator-5554 shell dumpsys power
adb -s emulator-5554 shell dumpsys wifi
adb -s emulator-5554 logcat -d --pid=VERIFIED_APP_PID
adb -s emulator-5554 shell cmd media_session dispatch pause
adb -s emulator-5554 shell cmd media_session dispatch play
```

Active playback must show an active media session, PLAYING state, a
`mediaPlayback` foreground service/notification, and the audio-service partial
wake lock. Streaming also requests `BPlayer:streaming`. A manifest declaration
or passing fake-handler test proves none of these native transitions.

The release regression reproduced on API 37: `audio_service` looked up
`drawable/audio_service_stop` by name, but the release shrinker had removed it.
Android 13+ builds Stop as a custom action; icon ID zero threw
`IllegalArgumentException: You must specify an icon resource id to build a CustomAction`
before publishing state or entering foreground mode. Metadata appeared, but the
session stayed inactive/NONE and `startForegroundCount` stayed zero. Preserve
`@drawable/audio_service_*` and `@drawable/ic_stat_audio` in the app's raw keep
rules and check the **packaged APK** with the script above. Do not remove Stop,
disable the shrinker, add speculative CDN retries, or request battery exemptions.

## Repeatable real-native lifecycle probe

`tool/android_playback_probe.dart` uses the production engine, player,
audio-session and media-service adapters with original synthetic audio and its
own temporary SQLite database. It never initializes an account or user library.
It is a separate opt-in entry point, not a production diagnostic endpoint.

From the staged source, retaining the local development signing environment:

```bash
flutter build apk --release --target-platform android-x64 \
  -t tool/android_playback_probe.dart --dart-define=ANDROID_PLAYBACK_PROBE=true
adb -s emulator-5554 install -r build/app/outputs/flutter-apk/app-release.apk
adb -s emulator-5554 shell am force-stop dev.bplayer.bplayer
adb -s emulator-5554 shell am start -n dev.bplayer.bplayer/.MainActivity
adb -s emulator-5554 forward tcp:8765 tcp:8765
curl --fail http://127.0.0.1:8765/state
python3 .github/scripts/verify-android-playback.py \
  --adb "$ANDROID_HOME/platform-tools/adb" --serial emulator-5554
```

Wait until `/state` responds before running the verifier. It binds a bounded
range-audio fixture to host loopback port 8766, reached by the emulator through
10.0.2.2. It checks real native position, not Android's extrapolated progress:
local and streaming playback, OS pause/play/seek/next/previous, Home, three
minutes asleep per source, continued network reads, foreground/wake ownership,
exact app task removal, headless OS controls, same-process Activity reattachment,
Stop followed by UI closure, and Force stop. The script refuses physical devices.
Restart the probe before every run; partial runs can leave a selected track and
native-error counters. Previous deliberately restarts a chapter after its first
three seconds, matching the production controller, rather than always skipping
to an earlier chapter.
The existing `androidStopForegroundOnPause=false` policy retains native
foreground/wake ownership while the UI is bound, even after Stop deactivates the
media session. Verify its release after the last Activity detaches. Do not
silently change that policy: background interruption/reconnect resume must not
regress because Android rejects a new foreground-service start.

Wait for seek/open and screen-off transitions to finish before asserting or
sending the next command. Android's `input`/media shell commands enqueue work.
Use observation windows long enough for native position-event cadence and
emulator transition jitter; the verifier still requires sustained progress
against measured host time. Removing the exact app task with
`am stack remove TASK_ID` is not
`am force-stop`; confirm it disappears from `am stack list`.

For visual OS evidence, expand the notification shade and capture with
`adb exec-out screencap -p` outside the checkout. Inspect controls and metadata.
Windows screenshots cannot prove the Android media tray.

On failure, preserve a bounded log, then explicitly stop the synthetic app.
The verifier removes its ADB forward and closes its host server. Force stop
leaves the bounded probe files until the owned emulator app is uninstalled.
After verification, stop the owned emulator through its exact tool session or
verified numeric process ID. Keep installed SDK/AVD caches for reuse. Do not kill
other emulators, clear a real phone, delete the toolchain root, or commit logs,
screenshots, generated audio, keystores, or APKs.

Report emulator results and physical-device gaps separately. Do not claim CDN
expiry was fixed without reproducing it, or that process death cannot stop audio.

## Official references

- [Android SDK tools](https://developer.android.com/tools)
- [Emulator acceleration](https://developer.android.com/studio/run/emulator-acceleration)
- [Android licenses](https://developer.android.com/studio/terms)
- [Google SDK metadata](https://dl.google.com/android/repository/repository2-3.xml)
- [Background media playback](https://developer.android.com/media/media3/session/background-playback)
- [Media controls](https://developer.android.com/media/implement/surfaces/mobile)
- [Resource shrinking and keep rules](https://developer.android.com/topic/performance/app-optimization/customize-which-resources-to-keep)
