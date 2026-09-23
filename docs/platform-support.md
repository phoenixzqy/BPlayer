# Platform support

## Current status

Windows is BPlayer's primary development and verification host. Android and iOS
are the primary product targets, while macOS and Windows are supported desktop
targets. A successful Windows cycle gives useful evidence for shared Flutter
behavior but does not certify mobile lifecycle, secure storage, background
playback, Bluetooth routing, permissions, or store packaging.

| Platform | Current support |
|---|---|
| Windows | Native playback, persistence, packaging, and the primary automated verification cycle |
| Android | Native media controls, foreground playback, audio focus, task-removal ownership, and playback-scoped Wi-Fi locking |
| iOS | Background-audio configuration, native media controls, and audio-session integration |
| macOS | Desktop scaffold and release artifact; native behavior still requires host validation |
| Web | Branding/icon preview only; BPlayer is not a supported browser player |

## Background playback and media controls

Android and iOS expose playback through native system media controls. Screen
locking or backgrounding does not dispose an active player. Removing the Android
recent task does not stop active playback, while force-stop and operating-system
process termination do.

Disconnecting an active headset pauses playback. Reconnection can resume only a
route-loss pause for the same eligible output within ten minutes and only after
focus and route revalidation. Manual pause, a different route, sleep expiry,
errors, and unresolved interruptions cancel automatic resume.

Older Android versions can require manual or headset/car play after reconnection
because a connected-device list does not prove which audio route is active.

## Validation boundary

Emulator media-session checks do not certify physical-device battery management,
Bluetooth firmware, vendor lifecycle behavior, or iOS background execution.
BPlayer provides standard Bluetooth media controls; it is not a Tesla app and
does not claim Android Auto or CarPlay certification.

Contributors diagnosing Android-native playback should follow the canonical
[Android playback debugging workflow](../.github/skills/android-playback-debugging/SKILL.md).
General validation scope is defined by the
[Flutter development cycle](../.github/skills/flutter-dev-cycle/SKILL.md).
